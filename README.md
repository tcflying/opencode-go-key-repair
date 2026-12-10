# opencode-go-key-repair

一个真实排查做成的可复用 agent skill（Codex / Claude / Orca 通用 `SKILL.md`）：**OpenCode Go 返回 403、或者 magpie 分组被「held away」拦下时，怎么查、怎么修、怎么证明修好了。**

适用症状：

- 上游返回 `403 permission_error: This workspace doesn't have OpenCode Go. Subscribe at … or use an API key from a workspace that has Go.`
- 或者 magpie 自己返回 `403: Every account or key behind group/X is one the routing group X is held away from: it is held to other accounts, or names another account for the model.`
- 表现上就是：某个会话的模型分组全挂，子代理和后台任务批量失败，界面只说「认证失败，请稍后重试」，重试也没用。

一句话根因：Go 订阅是**按工作区**开通的，而且**每个账号只能有一个 Go 订阅**；钥匙绑在哪个工作区就跟着哪个工作区走。分组又是按**账号 id（= sha256(钥匙) 前 10 位）**绑定的，所以换钥匙必须同步重绑分组，否则会从「上游 403」变成「网关自己 403」。

包里有什么：

- `SKILL.md` —— 根因模型、只读排查步骤（逐把实测、算账号 id、看工作区有没有 Go）、修复步骤（新建钥匙 → 备份 → 替换 → 重绑 → 验证）、7 个真实踩过的坑。
- `scripts/test-opencode-go-keys.ps1` —— 逐把实测本地 `providers.json` 里的 opencode-go 钥匙，打印名字 / 账号 id / 状态码，不打印钥匙明文。

## 用法

把 `SKILL.md` 放进你的 skill 目录即可：

- Codex：`~/.codex/skills/opencode-go-key-repair/SKILL.md`
- Claude Code：`~/.claude/skills/opencode-go-key-repair/SKILL.md`
- MiniMax Code：`~/.minimax/skills/opencode-go-key-repair/SKILL.md`
- Orca bot 自己的技能：`<bot home>/skills/opencode-go-key-repair/SKILL.md`

自检脚本是 PowerShell，只在本机有 `~/.config/magpie/providers.json` 时有意义；纯排查步骤（`SKILL.md` 里的 curl/接口调用）不依赖它。

## 免责

结论来自一次真实排查（2026-12-11，三个 Google 账号 + magpie 网关 + opencode-go 上游）。其中的接口路径、模型名（如 `deepseek-v4.1-flash`）和本机端口（3425）会随版本变化，用之前先确认当前环境的实际值；账号 id 取 sha256 前 10 位是本次实测验证的规律，如果上游改了算法，以 `GET /v1/magpie/accounts` 返回的真实 id 为准。
