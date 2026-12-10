# test-opencode-go-keys.ps1 - 逐把实测本机 magpie 里的 opencode-go 钥匙。
# 打印 名字 / 账号 id（sha256 前 10 位）/ 状态码；不打印钥匙明文。
# 用法：pwsh -File test-opencode-go-keys.ps1 [-Config <providers.json 路径>]
param(
  [string]$Config = (Join-Path $env:USERPROFILE '.config\magpie\providers.json')
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Config)) { throw "找不到配置：$Config" }

$j = Get-Content $Config -Raw | ConvertFrom-Json
$prov = $j.providers | Where-Object { $_.id -eq 'opencode-go' }
if (-not $prov) { throw '配置里没有 opencode-go 供应商' }

$list = @([pscustomobject]@{ name = $prov.keyName + ' (默认)'; key = $prov.key })
foreach ($k in $prov.keys) { $list += [pscustomobject]@{ name = $k.name; key = $k.key } }

$base = 'https://opencode.ai/inference/go/openai/v1'
foreach ($e in $list) {
  $sha = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($e.key))
  $accountId = -join ($sha | ForEach-Object { $_.ToString('x2') })
  $accountId = $accountId.Substring(0, 10)

  # 必须带 x-opencode-session，否则只会拿到 400 MissingSessionID，测不到 Go 权限
  $headers = @{
    Authorization        = 'Bearer ' + $e.key
    'x-opencode-session' = 'diag-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    'Content-Type'       = 'application/json'
  }
  $body = @{ model = 'deepseek-v4.1-flash'; max_tokens = 1; messages = @(@{ role = 'user'; content = 'hi' }) } |
    ConvertTo-Json -Depth 5

  $status = 'ERR'
  $note = ''
  try {
    $r = Invoke-WebRequest -Uri "$base/chat/completions" -Method Post -Headers $headers -Body $body -TimeoutSec 45 -SkipHttpErrorCheck
    $status = $r.StatusCode
    if ($r.StatusCode -ge 400) {
      $c = $r.Content -replace '\s+', ' '
      if ($c -match '"workspace"\s*:\s*"([^"]+)"') { $note = 'workspace=' + $Matches[1] }
      else { $note = $c.Substring(0, [Math]::Min(120, $c.Length)) }
    }
  } catch {
    $note = $_.Exception.Message
  }
  "{0,-20} account={1} status={2} {3}" -f $e.name, $accountId, $status, $note
}
