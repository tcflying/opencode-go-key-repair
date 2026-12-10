---
name: opencode-go-key-repair
description: OpenCode Go 403 的完整排查与修复，覆盖两类症状：(1) 上游返回 "This workspace doesn't have OpenCode Go"（钥匙建在没开 Go 的工作区）；(2) magpie 自己返回 "Every account or key behind group/X is one the routing group X is held away from"（分组引用的账号 id 与钥匙对不上）。含逐把实测、在有 Go 的工作区新建钥匙、替换配置并重绑分组、实测验证，以及账号 id = sha256(key) 前 10 位、x-opencode-session 头、分组 accounts 绑定等关键坑。
---

# OpenCode Go 403：钥匙绑错工作区的排查与修复

## 什么时候用

- 请求返回 403 `permission_error`：`This workspace doesn't have OpenCode Go. Subscribe at https://opencode.ai/console/<org>/go, or use an API key from a workspace that has Go.`
- magpie 自己返回 403：`Every account or key behind group/X is one the routing group X is held away from: it is held to other accounts, or names another account for the model.`
- 表现为：某个会话的模型分组全挂，子代理/后台任务批量失败，界面只显示「认证失败，请稍后重试」；重试没用，因为这是权限错误不是网络错误。

适用场景：magpie（或任何 opencode 兼容网关）把 `opencode-go` 当上游供应商，账号体系是 opencode.ai 控制台的工作区。

## 根因模型

1. **Go 订阅按工作区开通，且每个账号只能有一个 Go 订阅。** 控制台原话：「每个账号只能有一个 Go 订阅」「Go Teams 按工作区订阅」。
2. **钥匙属于创建它时所在的工作区。** 钥匙所在工作区没开 Go → 这把钥匙的所有请求 403，跟钥匙本身对不对无关。
3. **账号 id = sha256(key) 的前 10 位十六进制。** magpie 的分组用 `provider/model:level#<账号id>` 和 `accounts: ["provider/<账号id>"]` 绑定具体账号。**换钥匙就是换账号 id**，分组里的引用必须同步改，否则 magpie 认不出这个账号，报「held away」。
4. 所以修法不是「换一把能用的钥匙」，而是：**每把钥匙都必须建在它那个账号已经开通 Go 的工作区里**，再把分组重新绑到新的账号 id。

## 排查步骤（只读）

1. 列出 magpie 里 opencode-go 的所有钥匙：`~/.config/magpie/providers.json` → `providers[id=opencode-go]` → `key` / `keyName` / `keys[]`。

2. **逐把实测**（必须带 `x-opencode-session` 头）：

   ```http
   POST https://opencode.ai/inference/go/openai/v1/chat/completions
   Authorization: Bearer <key>
   x-opencode-session: <任意 id>
   {"model":"deepseek-v4.1-flash","max_tokens":1,"messages":[{"role":"user","content":"hi"}]}
   ```

   - 403 → 报错 JSON 里的 `metadata.workspace` 就是这把钥匙的工作区。
   - 200 → 这把钥匙可用。
   - 只调 `/models` 返回 200 **不能**证明有 Go 权限；不带会话头只会得到 400 `MissingSessionID`，同样测不到权限。

3. 算账号 id：`sha256(key)` 前 10 位十六进制。和分组定义里的 `#id` 对照，确认每个分组绑的是哪把钥匙——这一步能解释「为什么偏偏是这个分组挂」。

4. 判断工作区有没有 Go：登录 opencode.ai 控制台。
   - 工作区的 `/go` 页面：显示「你已在工作区 X 开通 Go」= 有；只有「订阅 Go Teams」按钮 = 没有。
   - 账号页「已连接的工作区」能看出钥匙各自绑在哪个工作区。
   - 页面显示「未找到工作区」= 那个工作区不属于当前账号（已被删除，或属于另一个账号）。

## 修复步骤

1. **在有 Go 的那个工作区里新建钥匙**：控制台 → 账号 → 个人 API 密钥 → 添加 API 密钥。
   - 工作区：选**已经开通 Go** 的那个（不是随便一个）。
   - 有效期：选「永不过期」，否则到期后同样的 403 会再来一次。
   - 权限：「仅模型」。
   - 创建后立刻 Copy，密钥只显示一次。

2. **备份** magpie 配置：`providers.json` 留一份 `.before`。

3. **替换钥匙**：把 `providers.json` 里对应 `keys[]` 的 `key` 值换成新钥匙。

4. **重绑分组**：把分组里引用旧账号 id 的地方换成新 id——`members` 里的 `#<id>` 和 `accounts` 数组都要改；分组如果原本没有 `accounts`，补一个与成员一致的值。

5. **验证（缺一不可）**：
   - 所有钥匙直连都 200；
   - 受影响的分组经网关都 200（`POST http://127.0.0.1:3425/v1/chat/completions`，`model` 用 `group/<分组id>`）；
   - 重新读配置文件，确认新 id 还在（没被应用覆盖回去）。

## 常见坑（都是真实踩过的）

1. **账号 id 是 10 位，不是 12 位。** 写错位数 → magpie 匹配不上账号 → 报「held away」。最稳的做法是用 `GET /v1/magpie/accounts` 拿真实 id 对照，别自己猜位数。
2. **截图里的 URL 会换行，org id 极易读错。** 一律以 API 报错里的 `metadata.workspace` 为准。
3. **不带 `x-opencode-session` 只测到 400**，会误以为钥匙是好的。
4. **分组没有 `accounts` 绑定时可能被 held away 拦住**，即使成员里写了 `#id`；补上 `accounts` 即可。
5. **每账号只有一个 Go 订阅**，不能靠「给另一个工作区也开一个 Go」解决，只能把钥匙建到已有 Go 的工作区里。
6. **不要在回复里回显钥匙明文**：写配置用脚本直接落盘，报告里最多给前 8 位。
7. magpie 会热加载 `providers.json`（换钥匙立即生效），但分组能否通过取决于文件里的 id 是否与真实账号 id 完全一致。

## 快速自检

`scripts/test-opencode-go-keys.ps1`：读取本地 `providers.json`，逐把实测并打印 `名字 / 账号 id / 状态码`（不打印钥匙明文）。

## 真实案例

2026-12-11：三个 Google 账号，magpie 的 opencode-go 有三把钥匙（datobig / gotounn / bestoffer）。实测 gotounn 与 bestoffer 的工作区没开 Go；分组 `ds4.1f-unngo0g` 绑 gotounn、`glm5.3-zpgo-g` 绑 bestoffer，于是主模型和顾问全部 403，唯一能用的 datobig 反而没被任何分组绑定。在各自已开通 Go 的工作区（Personal / Default）新建钥匙、替换配置并重绑分组后，三把钥匙与两个分组全部 200。
