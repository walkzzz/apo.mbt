#requires -Version 7.0
<#
.SYNOPSIS
  APO 编排台 UI 逐用户故事验证（T034）。通过 CDP 驱动一个真实浏览器页面。

.DESCRIPTION
  前置：本地静态服务器已起（`python -m http.server 8790 --directory dist`），
  浏览器以 `--remote-debugging-port` 打开该页面。

  五种用法：
    -Do "<文本>"     提交一条命令/任务，打印最近消息与任务树（探索用）
    -All             跑 US-1…US-9 九条故事断言，输出通过/失败表
    -Tamper          篡改审计链后重载，验证「篡改拒绝」
    -ClearIdb        删除 IndexedDB 持久层，回到 GENESIS 干净态
    -Edge            边界路径：超时上报 / 研讨升级 / 全员离线 / 离线边界 / 重试跑完
                      （需自行打开 `?demo=timeout`、`?demo=conflict` 两张页面，脚本会自动新开）

.PARAMETER Port
  CDP 端口，默认 9240。
.PARAMETER Url
  页面地址，默认 http://localhost:8790/。
.PARAMETER MaxSkip
  允许的「跳过」条数上限，默认 -1 表示不设上限（人手动探索时用）。
  门禁与 CI 必须给数：环境缺席可以被接受，但「缺席多少」要有预算，
  否则跳过就没有上限，等于「少验一点也算绿」（T046）。
#>
[CmdletBinding()]
param(
  [int]$Port = 9240,
  [string]$Url = 'http://localhost:8790/',
  [string]$Do = '',
  [switch]$All,
  [switch]$Tamper,
  [switch]$ClearIdb,
  [switch]$Edge,
  [int]$DoWait = 3,
  [int]$WaitSec = 90,
  [string]$Watch = '',
  [int]$WatchSec = 25,
  [string]$Eval = '',
  [int]$EvalWait = 0,
  [switch]$Overlap,
  [switch]$Bootstrap,
  [switch]$Teardown,
  [int]$MaxSkip = -1
)

$ErrorActionPreference = 'Stop'
# 输出统一走 UTF-8：否则重定向到日志文件时中文全成乱码，门禁失败时根本没法读证词。
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8; $OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ---- 无人值守化（T041）：把「先手工起静态服务与浏览器」这一步收进脚本 ----
#
# 之前每条断言都要人先起 `python -m http.server 8790 --directory dist` 与一个带
# `--remote-debugging-port` 的浏览器，于是 GUI 断言进不了 G1–G9，FR-027 / SC-009 只能挂白名单。
# 现在 `-Bootstrap` 自己起（只起缺的那个），`-Teardown` 收掉自己起的那份。
#
# 为什么把「收」做成单独开关而不是 Try/Finally：这个脚本有十几个 exit 分支（探索/篡改/边界/
# 故事各自早退），包一层 finally 要动所有分支；落一份 pid 文件、由调用方显式收，反而更难漏。
# 代价是「忘了 -Teardown 会留进程」——所以 pid 文件里写清楚是谁起的。

function Test-Port {
  param([int]$Port, [int]$TimeoutMs = 700)
  $client = New-Object Net.Sockets.TcpClient
  try { return $client.ConnectAsync('127.0.0.1', $Port).Wait($TimeoutMs) } catch { return $false }
  finally { $client.Close() }
}

function Find-Python {
  foreach ($cand in @('python', 'python3', 'py')) {
    $cmd = Get-Command $cand -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
  }
  return $null
}

function Find-Edge {
  # 注意别写成 "$env:ProgramFiles(x86)\..."：PowerShell 会把 `$env:ProgramFiles` 后面那截
  # `(x86)` 当字面量，拼出来是 `C:\Program Files(x86)\...`（少一个反斜杠），永远 Test-Path 失败。
  $cands = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
  )
  foreach ($cand in $cands) { if ($cand -and (Test-Path -LiteralPath $cand)) { return $cand } }
  $cmd = Get-Command 'msedge' -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}

function Invoke-Bootstrap {
  param([int]$Port, [string]$Url)
  $parts = [System.Uri]$Url
  $httpPort = $parts.Port
  $started = @()
  $root = Split-Path -Parent $PSScriptRoot
  New-Item -ItemType Directory -Force -Path (Join-Path $root '_build') > $null
  $pidFile = Join-Path $root '_build\ui-gate.pids.json'
  # 每起一个就立刻落盘：否则中途 throw（比如找不到浏览器）会留下没人认领的服务进程，
  # 下次 `-Bootstrap` 又会「复用」它，问题被藏起来。
  $savePids = {
    if ($started.Count -gt 0) { $started | ConvertTo-Json -Compress | Set-Content $pidFile -Encoding utf8 }
  }

  if (-not (Test-Port -Port $httpPort)) {
    $py = Find-Python
    if (-not $py) { throw "端口 $httpPort 没服务，且本机找不到 python（无法自启静态服务）" }
    $dist = Join-Path $root 'dist'
    if (-not (Test-Path (Join-Path $dist 'index.html'))) { throw "dist/ 不存在或没有 index.html：先跑 scripts/build_web.sh" }
    $log = Join-Path $root '_build\ui-gate-http.log'
    $proc = Start-Process -FilePath $py -ArgumentList @('-m', 'http.server', "$httpPort", '--directory', $dist) `
      -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $started += @{ Kind = 'http'; Pid = $proc.Id; Port = $httpPort }
    & $savePids
    $ok = $false
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 400
      if (Test-Port -Port $httpPort) { $ok = $true; break }
    }
    if (-not $ok) { throw "静态服务没能在 12 秒内起来（看 $log）" }
    Write-Host "[自启] 静态服务 $httpPort（pid $($proc.Id)）"
  } else {
    Write-Host "[复用] 静态服务 $httpPort 已在线"
  }

  if (-not (Test-Port -Port $Port)) {
    $edge = Find-Edge
    if (-not $edge) { throw "调试端口 $Port 没开，且本机找不到 msedge" }
    $profile = Join-Path $root "_build\edge-profile"
    $proc = Start-Process -FilePath $edge -PassThru -WindowStyle Hidden -ArgumentList @(
      '--headless=new', "--remote-debugging-port=$Port", "--user-data-dir=$profile",
      '--no-first-run', '--disable-gpu', 'about:blank'
    )
    $started += @{ Kind = 'browser'; Pid = $proc.Id; Port = $Port }
    & $savePids
    $ok = $false
    for ($i = 0; $i -lt 40; $i++) {
      Start-Sleep -Milliseconds 400
      try { [void](Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 2); $ok = $true; break } catch { }
    }
    if (-not $ok) { throw "浏览器调试端口 $Port 没能在 16 秒内响应" }
    Write-Host "[自启] 无头浏览器（pid $($proc.Id)，profile _build\edge-profile）"
  } else {
    Write-Host "[复用] 调试端口 $Port 已在线"
  }

  if ($started.Count -gt 0) {
    Write-Host "[自启] 退出时请跑：-Teardown（pid 见 _build\ui-gate.pids.json）"
  }

  # 页面本身：没有就开一张
  try { [void](Get-Page -Port $Port -Url $Url) } catch {
    [void](Invoke-WebRequest -Method Put -TimeoutSec 10 -Uri (
        "http://127.0.0.1:$Port/json/new?" + [uri]::EscapeDataString($Url)))
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 400
      try { [void](Get-Page -Port $Port -Url $Url); break } catch { }
    }
    Write-Host "[自启] 新开页面 $Url"
  }

  # 冷启动必须等页面真正挂载：新开的 target 一开始是空的 about:blank 过渡态，
  # 这时喂输入框只会得到 null（WebIDL 报「Illegal invocation」，看着像脚本写坏）。
  $ready = $false
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 500
    try { if (Eval-Js "!!document.querySelector('input') && document.body.innerText.length > 0" -TimeoutSec 10) { $ready = $true; break } } catch { }
  }
  if (-not $ready) { Write-Host "[自启] 警告：页面 20 秒内没挂载出输入框（bundle 太大或服务刚起）" }
  else { Write-Host '[自启] 页面已就绪' }
}

function Invoke-Teardown {
  $root = Split-Path -Parent $PSScriptRoot
  $pidFile = Join-Path $root '_build\ui-gate.pids.json'
  if (-not (Test-Path $pidFile)) { Write-Host '[收场] 没有自启记录，什么都不用收'; return }
  $items = Get-Content $pidFile -Raw | ConvertFrom-Json
  foreach ($item in @($items)) {
    try {
      Stop-Process -Id $item.Pid -Force -ErrorAction Stop
      Write-Host "[收场] 已停 $($item.Kind) pid $($item.Pid)"
    } catch {
      Write-Host "[收场] $($item.Kind) pid $($item.Pid) 已不在（可能自己退了）"
    }
  }
  Remove-Item $pidFile -Force
}


function Get-Page {
  param([int]$Port, [string]$Url)
  # Invoke-RestMethod 把 JSON 数组当单个管道对象返回（不会自动展开）：
  # 必须先落到变量再过滤，否则 Where-Object 拿到的是整个数组，过滤条件恒真。
  $list = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 6
  $pages = $list | Where-Object { $_.type -eq 'page' -and $_.url -eq $Url }
  if (-not $pages) { throw "CDP $Port 上找不到页面 $Url（浏览器是否已打开该地址？）" }
  return @($pages)[0]
}

function New-Conn {
  param([string]$WsUrl, [int]$TimeoutSec = 60)
  $ws = [System.Net.WebSockets.ClientWebSocket]::new()
  $cts = [System.Threading.CancellationTokenSource]::new()
  $cts.CancelAfter([TimeSpan]::FromSeconds($TimeoutSec))
  $ws.ConnectAsync([Uri]$WsUrl, $cts.Token).GetAwaiter().GetResult()
  return @{ Socket = $ws; Token = $cts.Token }
}

function Send-Msg {
  param($Conn, [hashtable]$Message)
  $json = $Message | ConvertTo-Json -Depth 10 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  [void]$Conn.Socket.SendAsync([ArraySegment[byte]]::new($bytes),
    [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $Conn.Token).GetAwaiter().GetResult()
}

function Read-Msg {
  param($Conn, [int]$Id)
  $buffer = New-Object byte[] 524288
  while ($true) {
    $sb = [System.Text.StringBuilder]::new()
    do {
      $res = $Conn.Socket.ReceiveAsync([ArraySegment[byte]]::new($buffer), $Conn.Token).GetAwaiter().GetResult()
      if ($res.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) { throw 'CDP 连接被关闭' }
      [void]$sb.Append([Text.Encoding]::UTF8.GetString($buffer, 0, $res.Count))
    } while (-not $res.EndOfMessage)
    $msg = $sb.ToString() | ConvertFrom-Json
    if ($Id -eq 0 -or $msg.id -eq $Id) { return $msg }
  }
}

function Eval-Js {
  param([string]$Expr, [int]$TimeoutSec = 90, [switch]$NoWait)
  try { $page = Get-Page -Port $Port -Url $Url } catch {
  # 页面被上一轮清场关掉了：自己开一张，别让验收卡在「浏览器没开页」
  [void](Invoke-WebRequest -Method Put -TimeoutSec 10 -Uri (
      "http://127.0.0.1:$Port/json/new?" + [uri]::EscapeDataString($Url)))
  Start-Sleep -Seconds 7
  $page = Get-Page -Port $Port -Url $Url
}
  $conn = New-Conn -WsUrl $page.webSocketDebuggerUrl -TimeoutSec $TimeoutSec
  try {
    Send-Msg $conn @{
      id     = 7
      method = 'Runtime.evaluate'
      params = @{ expression = $Expr; returnByValue = $true; awaitPromise = $true }
    }
    if ($NoWait) { Start-Sleep -Milliseconds 400; return $null }
    $reply = Read-Msg $conn 7
    if ($reply.result.exceptionDetails) {
      throw "页面抛错：$($reply.result.exceptionDetails.exception.description)"
    }
    return $reply.result.result.value
  } finally {
    try { $conn.Socket.Dispose() } catch { }
  }
}

function Get-Text { return (Eval-Js 'document.body.innerText' -TimeoutSec 30) }

function Submit-Text {
  param([string]$Text)
  $payload = $Text | ConvertTo-Json -Compress
  # 两步必须分开：框架的 input 处理是异步的（派发后要等一次重渲染），
  # 同一次 evaluate 里赋值+派发+点击会读到旧模型（输入为空 → 点击无效）。
  $setExpr = @"
(() => {
  const input = document.querySelector('input');
  if (!input) return 'no-input';
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  setter.call(input, $payload);
  input.dispatchEvent(new Event('input', { bubbles: true }));
  return 'typed';
})()
"@
  # 键入后必须读回确认：清场刚重载时模型还没挂好，赋值+派发会被丢掉，
  # 结果是「点了按钮但输入框是空的」，脚本只会看到「什么都没发生」。
  # 这种静默丢输入是 D25 的根因（`-All` 偶发 US-1/US-7 双红）。
  # 冷启动时页面还没挂载，`document.querySelector('input')` 是 null——WebIDL 抛的是
  # 「Illegal invocation」而不是「null 引用」，看着像脚本 bug。这里直接判空 + 重试。
  $typed = $false
  for ($i = 0; $i -lt 6 -and -not $typed; $i++) {
    [void](Eval-Js $setExpr -TimeoutSec 15)
    Start-Sleep -Milliseconds 200
    try {
      $back = Eval-Js "document.querySelector('input').value" -TimeoutSec 10
      if ($back -eq $Text) { $typed = $true } else { Start-Sleep -Milliseconds 300 }
    } catch { Start-Sleep -Milliseconds 300 }
  }
  if (-not $typed) { Write-Host "[键入] 输入框未接受文本：$Text" }
  Start-Sleep -Milliseconds 250
  # 同步 XHR 会卡住渲染进程：点击发完就走，不等这条 evaluate 返回。
  [void](Eval-Js "document.querySelector('button').click(); 'clicked'" -TimeoutSec 10 -NoWait)
}

function Wait-Text {
  param([string]$Pattern, [int]$Seconds = 60)
  $deadline = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 2
    try { $text = Get-Text } catch { continue }
    if ($text -match $Pattern) { return $text }
  }
  return $null
}

function Assert-Story {
  param([string]$Id, [string]$Name, [string[]]$Needles, [string]$Text)
  # 断言写法：默认字面量精确匹配；以 `re:` 开头表示正则（用于「同一语义、多种文案」）。
  $missing = @()
  foreach ($needle in $Needles) {
    if ($needle.StartsWith('re:')) {
      if ($Text -notmatch $needle.Substring(3)) { $missing += $needle.Substring(3) }
    } elseif ($Text -notmatch [regex]::Escape($needle)) {
      $missing += $needle
    }
  }
  return [pscustomobject]@{
    Id      = $Id
    Story   = $Name
    Passed  = ($missing.Count -eq 0)
    Skipped = $false
    Missing = ($missing -join ' / ')
  }
}

function Skip-Story {
  param([string]$Id, [string]$Name, [string]$Reason)
  # 「跳过」不是「通过」：环境没到位时既不许判红（那不是产品缺陷），也不许记绿（那是假绿）。
  # 汇总里单列一栏，读报告的人一眼能看出这条断言这次到底有没有跑。
  return [pscustomobject]@{
    Id      = $Id
    Story   = $Name
    Passed  = $false
    Skipped = $true
    Missing = "跳过：$Reason"
  }
}

function Show-Results {
  param($Results, [int]$Width = 8, [string]$Kind = '场景', [string]$Mode = 'All')
  $pass = @($Results | Where-Object { $_.Passed }).Count
  $skip = @($Results | Where-Object { $_.Skipped }).Count
  $fail = @($Results | Where-Object { -not $_.Passed -and -not $_.Skipped }).Count
  Write-Host ''
  Write-Host ("{0,-$Width} {1,-16} {2,-6} {3}" -f '编号', $Kind, '结果', '缺口/备注')
  foreach ($r in $Results) {
    $flag = if ($r.Passed) { '✔' } elseif ($r.Skipped) { '—' } else { '✘' }
    Write-Host ("{0,-$Width} {1,-16} {2,-6} {3}" -f $r.Id, $r.Story, $flag, $r.Missing)
  }
  Write-Host ''
  $line = "通过 $pass / $($Results.Count)"
  if ($skip -gt 0) { $line += "（跳过 $skip，失败 $fail）" }
  Write-Host $line
  $script:LastPass = $pass
  $script:LastSkip = $skip
  $script:LastFail = $fail
  Write-GateLedger -Mode $Mode -Pass $pass -Skip $skip -Fail $fail -Total $Results.Count
}

function Assert-SkipBudget {
  # 「跳过」本来是诚实的，但没有上限的诚实会变成漏洞：这里少验两条、那里少验三条，
  # 加起来仍然是 exit 0，读日志的人只看到「通过」。所以跳过要有预算，超支即红（T046）。
  # 预算按「环境既定缺席」给数：CI 上没有本地模型，最多 2 条（US-7 的接入提示与语义解析）。
  if ($MaxSkip -lt 0) { return }
  if ($script:LastSkip -gt $MaxSkip) {
    Write-Host "✗ 跳过 $($script:LastSkip) 条 > 预算 $MaxSkip 条：缺席超出预期，不算通过"
    exit 4
  }
  Write-Host "跳过预算 $MaxSkip 条，实际 $($script:LastSkip) 条——未超支"
}

function Write-GateLedger {
  param([string]$Mode, [int]$Pass, [int]$Skip, [int]$Fail, [int]$Total)
  # 「连续多轮 16/16」是摘白名单的条件。条件是数字，就不该靠人记：
  # 每次跑完追加一行，再数尾部连续几轮「零失败且零跳过」。
  $root = Split-Path -Parent $PSScriptRoot
  $dir = Join-Path $root '_build'
  New-Item -ItemType Directory -Force -Path $dir > $null
  $file = Join-Path $dir 'ui-gate-ledger.jsonl'
  # via 区分「门禁里跑的」与「人手动跑的」：摘白看的是前者——门禁每次都会跑，才算常态证据。
  $via = if ($env:APO_UI_VIA) { $env:APO_UI_VIA } else { 'manual' }
  # 记提交号：摘白条件是「连续 3 个提交上，门禁每次跑都全绿」。
  # 只数次数的话，同一天连跑三次就能凑满——那不是常态证据。
  $commit = 'unknown'
  try { $commit = (git -C $root rev-parse --short HEAD 2>$null) } catch { }
  if (-not $commit) { $commit = 'unknown' }
  $entry = [pscustomobject]@{
    ts    = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    mode  = $Mode
    via   = $via
    commit = $commit
    total = $Total
    pass  = $Pass
    skip  = $Skip
    fail  = $Fail
    llm   = $script:LlmUp
  }
  Add-Content -LiteralPath $file -Value ($entry | ConvertTo-Json -Compress) -Encoding utf8
  $all = @(Get-Content -LiteralPath $file -Encoding utf8 | Where-Object { $_.Trim() } | ForEach-Object {
      try { $_ | ConvertFrom-Json } catch { $null }
    } | Where-Object { $_ -ne $null })
  # 只数 via=gate 的尾部连续「零失败 / 零跳过」记录：手动单跑再多，也不等于门禁每次都会跑。
  # T044：按**提交**取最优记录再数连续——
  #   之前是逐行扫尾、遇非绿即断，于是一次「模型离线」的诚实记录（skip=2）就把链条切断了：
  #   环境降级被当成质量事件，摘白条件由机器的网络状​态而不是质量决定（D36）。
  #   现在：同一提交只要有一次门禁全绿记录，这个提交就算绿；离线记录既不加分也不断链。
  #   注意仍然要求「零失败零跳过」——离线那次自己不算绿，只是不再株连同提交。
  $best = @{}   # commit -> 该提交是否出现过门禁全绿记录
  $order = @()  # 提交首次出现顺序（老 → 新）
  foreach ($e in $all) {
    if ($e.via -ne 'gate') { continue }
    $key = if ($e.commit) { $e.commit } else { 'unknown' }
    if (-not $best.ContainsKey($key)) { $best[$key] = $false; $order += $key }
    $green = ($e.fail -eq 0) -and ($e.skip -eq 0) -and ($e.pass -eq $e.total)
    if ($green) { $best[$key] = $true }
  }
  $streak = 0
  for ($i = $order.Count - 1; $i -ge 0; $i--) {
    if ($best[$order[$i]]) { $streak++ } else { break }
  }
  $target = 3
  # T044：达标只是「数值条件」达成；摘不摘还要看用例锚点（trace_matrix 白名单理由里写着卡点）。
  # 这里不再直接喊「可以移除」——上一版那句话会把人推向一个会让 G8 变红的动作。
  $stage = if ($streak -ge $target) { "数值条件已达成；能不能摘看 trace_matrix.sh 白名单理由——用例锚点为 0 时摘了会变 untested" } else { "摘白需连续 $target 轮门禁全绿" }
  Write-Host "连续 $streak 轮门禁全绿——$stage"
  Write-Host "台账：_build\ui-gate-ledger.jsonl（本次第 $($all.Count) 条）"
}

# ---- 模式分派（必须放在全部函数定义之后：-Bootstrap 里要用 Get-Page）----
if ($Teardown) {
  Invoke-Teardown
  exit 0
}

if ($Bootstrap) {
  Invoke-Bootstrap -Port $Port -Url $Url
}

# 本地模型是否在线：决定「依赖 LLM 语义解析」的断言是判过还是如实跳过。
# 不做「服务没起就判红」——那不是产品缺陷，是环境没到位；但也不许当通过（那是假绿）。
#
# T058：这里原来是一行 `Invoke-WebRequest ... -TimeoutSec 3`，失败就当「模型未启动」。
# 实测这台机器上 Ollama 的 /api/tags 稳定在 2.04–2.06 秒（连测四次都是），
# 3 秒阈值只剩不到 1 秒余量；G10 同时还要起 python 静态服务与无头 Edge，
# 超支是常事。于是「探测超时」被写成「本地模型未启动」，一写就是十几轮，
# 而 ollama list 一直能列出 9 个模型、qwen3:8b 也在。
# 这与 T031/T055/T056 是同一族错误：把「我没问到」当成「它没有」。
#
# 现在分三态，且措辞不许含混：在线 / 探测失败（带原因与耗时）/ 强制离线。
$script:LlmUp = $false
$script:LlmProbe = 'unknown'
$llmProbeDetail = ''
# APO_LLM_PROBE_URL：只为取证存在。默认就是真地址；把它指到一个没人听的端口，
# 就能在不停 Ollama 的前提下复现「探测失败」这条分支——否则这条分支永远验不到，
# 而验不到的分支写进文档就等于没写。
$llmProbeUrl = if ($env:APO_LLM_PROBE_URL) { $env:APO_LLM_PROBE_URL } else { 'http://localhost:11434/api/tags' }
if (-not ($env:APO_LLM_FORCE_OFFLINE -eq '1')) {
  # 本地请求给 10 秒：实测 2 秒，留 5 倍余量；重试 2 次，避开 G10 起盘时的瞬时占满。
  foreach ($attempt in 1..3) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
      if ((Invoke-WebRequest $llmProbeUrl -TimeoutSec 10).StatusCode -eq 200) {
        $script:LlmUp = $true
        $script:LlmProbe = 'online'
        $llmProbeDetail = "第 ${attempt} 次探测成功，用时 $($sw.ElapsedMilliseconds)ms"
        break
      }
    } catch {
      $llmProbeDetail = "第 ${attempt} 次失败：$($_.Exception.GetType().Name)（$($sw.ElapsedMilliseconds)ms）"
    }
    Start-Sleep -Milliseconds 500
  }
  if (-not $script:LlmUp) { $script:LlmProbe = 'probe_failed' }
}
# APO_LLM_FORCE_OFFLINE=1：把「模型不在线」这件事变成可复现的输入，而不是靠停服务去赌。
# 存在的理由是取证——跳过预算（-MaxSkip）只有在真的跳过时才能被验证；
# 代价是它只会让断言更容易被跳过（不会让红的变绿），且跳过本身要过预算。
if ($env:APO_LLM_FORCE_OFFLINE -eq '1') {
  $script:LlmUp = $false
  $script:LlmProbe = 'forced_offline'
  Write-Host '[环境] 已按 APO_LLM_FORCE_OFFLINE=1 强制置为离线（取证跳过预算用）'
}
# 跳过理由必须说实话：探测失败不等于服务没起。把两者写成一句话，
# 就会让人去「启动 ollama」——而它本来就在跑。
$script:LlmSkipWhy = switch ($script:LlmProbe) {
  'forced_offline' { '本地模型已按 APO_LLM_FORCE_OFFLINE=1 强制置为离线' }
  'probe_failed' { "本地模型探测失败（$llmProbeDetail），不能判定为「未启动」" }
  default { '本地模型未启动' }
}
if ($Bootstrap -or $All -or $Edge -or $Overlap) {
  $state = switch ($script:LlmProbe) {
    'online' { '在线' }
    'forced_offline' { '强制离线' }
    default { "探测失败（$llmProbeDetail）——这是「没问到」，不是「没启动」" }
  }
  Write-Host ("[环境] 本地模型（localhost:11434）：" + $state + $(if ($script:LlmUp) { '' } else { '；依赖语义解析的断言将记为「跳过」' }))
  if ($MaxSkip -ge 0) { Write-Host "[环境] 跳过预算：$MaxSkip 条（超支 exit 4）" }
}
# ---- 探索模式：提交一条，看回复 ----
if (-not [string]::IsNullOrWhiteSpace($Do)) {
  Write-Host "提交：$Do（键入）"
  [void](Submit-Text -Text $Do)
  Write-Host '已点击提交，等待回复'
  Start-Sleep -Seconds $DoWait
  $t = Get-Text
  $lines = $t -split "`n"
  Write-Host '--- 最近 10 条消息 ---'
  $lines | Where-Object { $_ -match '^\[(主编排|系统|业务|研讨|告警|人工)\]' } |
    Select-Object -Last 10 | ForEach-Object { Write-Host "  $_" }
  # 侧栏面板：任务树这一段最能反映「中止/审批/重试」的结果
  $start = [array]::IndexOf($lines, '任务树 / 状态')
  if ($start -ge 0) {
    Write-Host '--- 任务树 / 状态 ---'
    $end = $start + 1
    while ($end -lt $lines.Count -and $lines[$end] -notin @('协同组', '审计日志')) { $end++ }
    $lines[$start..($end - 1)] | ForEach-Object { Write-Host "  $_" }
  }
  exit 0
}

# ---- 交错模式：任务解析还在路上时，界面能不能立刻回应管理命令（T038 证据） ----
if ($Overlap) {
  $task = '撰写技术方案：为跨模块调用链补充可观测埋点'
  Write-Host "[交错] 提交任务：$task"
  [void](Submit-Text -Text $task)
  # 只等「输入框被清空」，不等解析回来：清空说明 update 已经处理过这次提交。
  $deadline = (Get-Date).AddSeconds(20)
  $cleared = $false
  while (-not $cleared -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 150
    try { $cleared = (Eval-Js "document.querySelector('input').value === ''" -TimeoutSec 8) } catch { continue }
  }
  if (-not $cleared) { Write-Host '[交错] 输入框未被清空，无法判定（exit 4）'; exit 4 }
  Write-Host '[交错] 输入框已清空（解析仍在途），立刻提交 /status'
  [void](Submit-Text -Text '/status')
  $text = Wait-Text -Pattern '任务已受理.*撰写技术方案' -Seconds 60
  if (-not $text) { Write-Host '[交错] 等不到任务受理（exit 5）'; exit 5 }
  $lines = $text -split "`n"
  $acceptIdx = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Contains('任务已受理') -and $lines[$i].Contains('撰写技术方案')) { $acceptIdx = $i }
  }
  # /status 的回复行是「系统状态：…」。只要它落在受理行之前，就说明解析在途时界面已经回应。
  $statusIdx = -1
  for ($i = 0; $i -lt $acceptIdx; $i++) {
    if ($lines[$i].Contains('系统状态：')) { $statusIdx = $i }
  }
  # 同时确认这次 /status 是本次提交的（人工行在状态行之前）
  $echoIdx = -1
  for ($i = 0; $i -lt $statusIdx; $i++) {
    if ($lines[$i].Contains('[人工]/status')) { $echoIdx = $i }
  }
  $statusBefore = ($statusIdx -ge 0) -and ($echoIdx -ge 0)
  Write-Host "--- 交错片段 ---"
  $from = [Math]::Max(0, $acceptIdx - 8)
  $lines[$from..$acceptIdx] | ForEach-Object { Write-Host "  $_" }
  if ($statusBefore) {
    Write-Host '结论：解析在途期间 /status 已获回应（界面未阻塞，exit 0）'
    exit 0
  }
  Write-Host '结论：/status 的回应晚于任务受理，未能在解析期间插入（exit 6）'
  exit 6
}

# ---- 篡改模式 ----
if ($Tamper) {
  Write-Host '[篡改] 修改审计快照最后一条的 subject_id'
  $expr = @'
(async () => new Promise((ok, bad) => {
  const rq = indexedDB.open('apo-orchestrator', 1);
  rq.onsuccess = () => {
    const db = rq.result;
    const tx = db.transaction('audit', 'readwrite');
    const store = tx.objectStore('audit');
    const get = store.get('snapshot');
    get.onsuccess = () => {
      const snap = get.result;
      if (!snap || !snap.records || !snap.records.length) { bad('无审计快照'); return; }
      const idx = snap.records.length - 1;
      snap.records[idx].subject_id = 'tampered-by-t034';
      store.put(snap, 'snapshot');
    };
    tx.oncomplete = () => ok('tampered');
    tx.onerror = () => bad('写回失败');
  };
  rq.onerror = () => bad('打开失败');
}))()
'@
  [void](Eval-Js $expr -TimeoutSec 30)
  Write-Host '[篡改] 重载页面，等恢复提示'
  [void](Eval-Js 'location.reload(); "reloading"' -TimeoutSec 10 -NoWait)
  Start-Sleep -Seconds 8
  $text = Wait-Text -Pattern '校验|恢复|拒绝' -Seconds 40
  if (-not $text) { $text = Get-Text }
  $hit = ($text -split "`n") | Where-Object { $_ -match '审计|校验|篡改|拒绝|恢复' } | Select-Object -First 6
  $hit | ForEach-Object { Write-Host "  $_" }
  if ($text -match '校验：失败|校验失败|篡改') { Write-Host '结论：篡改被拒（exit 0）'; exit 0 }
  Write-Host '结论：未见篡改拒绝证据（exit 3）'
  exit 3
}

# ---- 边界模式：三条「上轮未验」的路径（超时上报 / 研讨升级 / 全员离线 / 离线边界 / 重试成功） ----
if ($Edge) {
  $results = @()
  $base = $Url.TrimEnd('/')
  function Ensure-Page {
    param([string]$Target)
    try { [void](Get-Page -Port $Port -Url $Target) } catch {
      [void](Invoke-WebRequest -Method Put -TimeoutSec 10 -Uri (
          "http://127.0.0.1:$Port/json/new?" + [uri]::EscapeDataString($Target)))
      Start-Sleep -Seconds 6
    }
  }

  # 每段开头换一张干净页面：复用页面带着上一轮历史（「等文案」会立刻命中旧文本→假绿），
  # 后台标签还可能被节流导致提交无响应。关掉同源旧页再开新页，代价几秒、结果确定。
  function Clean-New-Page {
    param([string]$Target)
    $list = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 6
    $stale = @($list | Where-Object { $_.type -eq 'page' -and $_.url -like "$base*" })
    foreach ($p in $stale) {
      try { [void](Invoke-WebRequest -Method Get -TimeoutSec 5 -Uri "http://127.0.0.1:$Port/json/close/$($p.id)") } catch {}
    }
    [void](Invoke-WebRequest -Method Put -TimeoutSec 10 -Uri ("http://127.0.0.1:$Port/json/new?" + [uri]::EscapeDataString($Target)))
    Start-Sleep -Seconds 7
    [void](Wait-Text -Pattern 'APO 编排台就绪' -Seconds 60)
  }

  # 每段开头重载：复用的页面带着上一轮的历史消息，
  # 「等某个文案出现」会立刻命中旧文本 → 断言变成假绿（本轮真实踩到）。
  function Reset-Page {
    [void](Eval-Js 'location.reload(); "reloading"' -TimeoutSec 10 -NoWait)
    Start-Sleep -Seconds 6
    [void](Wait-Text -Pattern 'APO 编排台就绪' -Seconds 60)
  }

  # ---- 0. 清库起步：注册表/任务/审计都归零，边界断言才不依赖上一轮残留 ----
  $Url = "$base/"
  Ensure-Page $Url
  Clean-New-Page -Target $Url
  [void](Eval-Js 'indexedDB.deleteDatabase("apo-orchestrator"); "cleared"')
  Start-Sleep -Seconds 2
  [void](Eval-Js 'location.reload(); "reloading"')
  Start-Sleep -Seconds 7
  [void](Wait-Text -Pattern 'APO 编排台就绪' -Seconds 60)

  # ---- A. 超时演示：执行失败 → 逐级上报 → 等待人工 → 重试 ----
  $Url = "$base/?demo=timeout"
  Ensure-Page $Url
  Clean-New-Page -Target $Url
  $text = Wait-Text -Pattern '演示模式' -Seconds 60
  if (-not $text) { $text = Get-Text }
  $results += Assert-Story 'Edge-1' '超时模式注入' @('演示模式', '「超时」') $text

  [void](Submit-Text -Text '撰写技术方案：为跨模块调用链补充可观测埋点')
  $text = Wait-Text -Pattern '已逐级上报' -Seconds $WaitSec
  if (-not $text) { $text = Get-Text }
  $results += Assert-Story 'Edge-2' '超时→逐级上报' @('超时：示例 Agent 模拟超时', '已逐级上报，等待人工介入') $text
  $timeoutId = $null
  if ($text -match '任务已受理：.*（任务 (task-\d+)，') { $timeoutId = $Matches[1] }
  $results += Assert-Story 'Edge-3' '上报后等待人工' @('[等待人工]') (Get-Text)
  if ($timeoutId) {
    [void](Submit-Text -Text "/retry $timeoutId")
    $text = Wait-Text -Pattern '任务重试' -Seconds 40
    $results += Assert-Story 'Edge-4' '中断态可重试' @("任务重试：$timeoutId", '以原请求重新提交') $text
  } else {
    $results += [pscustomobject]@{ Id = 'Edge-4'; Story = '中断态可重试'; Passed = $false; Missing = '未取到超时任务 id' }
  }

  # ---- B. 冲突演示：研讨 10 轮不收敛 → 升级；全员离线保护；注册表为空拒绝 ----
  $Url = "$base/?demo=conflict"
  Ensure-Page $Url
  Clean-New-Page -Target $Url
  $text = Wait-Text -Pattern '演示模式' -Seconds 60
  if (-not $text) { $text = Get-Text }
  $results += Assert-Story 'Edge-5' '冲突模式注入' @('演示模式', '「冲突」') $text

  [void](Submit-Text -Text '整理并交叉评审季度报告')
  $text = Wait-Text -Pattern '达到轮次上限' -Seconds $WaitSec
  if (-not $text) { $text = Get-Text }
  $results += Assert-Story 'Edge-6' '研讨不收敛→升级' @('不同意该方案', '达到轮次上限 10 未收敛', '已逐级上报') $text

  $tree = Get-Text
  $groupTask = $null
  if ($tree -match '「整理并交叉评审季度报告」（(task-\d+)）\[等待人工\]') { $groupTask = $Matches[1] }
  [void](Submit-Text -Text '/unload doc-agent')
  [void](Wait-Text -Pattern '已卸载：doc-agent' -Seconds 30)
  [void](Submit-Text -Text '/unload model-agent')
  [void](Wait-Text -Pattern '已卸载：model-agent' -Seconds 30)
  if ($groupTask) {
    [void](Submit-Text -Text "/approve $groupTask")
    $text = Wait-Text -Pattern '全员离线' -Seconds 60
    $results += Assert-Story 'Edge-7' '全员离线保护' @('研讨组全员离线（doc-agent,model-agent）', '按失败上报处理，不挂死等待') $text
  } else {
    $results += [pscustomobject]@{ Id = 'Edge-7'; Story = '全员离线保护'; Passed = $false; Missing = '未取到等待人工的协同组任务 id' }
  }

  [void](Submit-Text -Text '撰写技术方案：补充埋点')
  # 预取路径下这条提示要等一次网络往返才上屏（T038）：等**完整句式**，
  # 不能只等「注册表为空」——`/list` 的空表提示里也有这四个字，会提前命中（假失败）。
  $text = Wait-Text -Pattern '注册表为空：请先注册 Agent' -Seconds $WaitSec
  $results += Assert-Story 'Edge-8' '离线边界拒绝' @('注册表为空：请先注册 Agent') $text

  # ---- C. 正常模式：把 A 段那个「等待人工」的任务重试 → 这次真的跑完 ----
  # 注意：只有「等待人工 / 中断」可重试，`[已中止]` 是终态，`/retry` 不回话。
  $Url = "$base/"
  Ensure-Page $Url
  Clean-New-Page -Target $Url
  $text = Wait-Text -Pattern '已从持久层恢复' -Seconds 60
  if (-not $text) { $text = Get-Text }
  $retryId = if ($timeoutId) { $timeoutId } else { $null }
  if ($retryId) {
    [void](Submit-Text -Text "/retry $retryId")
    # 先等回声行，再等结果：页面里本来就有历史交付物，直接等结果会命中旧文本（假绿）。
    $echo = Wait-Text -Pattern "任务重试：$retryId" -Seconds 40
    if (-not $echo) { $echo = Get-Text }
    $results += Assert-Story 'Edge-9' '重试回声' @("任务重试：$retryId", '以原请求重新提交') $echo
    $text = Wait-Text -Pattern '【交付物】' -Seconds $WaitSec
    if (-not $text) { $text = Get-Text }
    $results += Assert-Story 'Edge-10' '重试产出交付' @('任务已受理', '【交付物】') $text
  } else {
    $results += [pscustomobject]@{ Id = 'Edge-9'; Story = '重试跑完'; Passed = $false; Missing = '恢复后没有可重试的已中止任务（先跑一次 -Edge 的 A 段）' }
    $results += [pscustomobject]@{ Id = 'Edge-10'; Story = '重试产出交付'; Passed = $false; Missing = '同上' }
  }

  # ---- D. 心跳：阈值压到 4s，注册一个「远端风格」Agent（无 runner）→ 超时判离线 ----
  $Url = "$base/?hb=4"
  Ensure-Page $Url
  Clean-New-Page -Target $Url
  $text = Wait-Text -Pattern '已从持久层恢复' -Seconds 60
  [void](Submit-Text -Text '/status')
  $text = Wait-Text -Pattern '心跳阈值 4s' -Seconds 40
  if (-not $text) { $text = Get-Text }
  # 进程内示例团队（有 runner）不该被判离线
  $results += Assert-Story 'Edge-11' '读数含心跳阈值' @('re:在线 [2-9]｜离线') $text

  $hbId = "a-hb$([DateTimeOffset]::Now.ToUnixTimeSeconds())"
  [void](Submit-Text -Text "/register $hbId 巡检Agent 巡检")
  [void](Wait-Text -Pattern "Agent 已接入：$hbId" -Seconds 40)
  # Edge-12：从这行起**不再提交任何命令**，只读页面——判定必须由后台心跳自己完成。
  $silent = Wait-Text -Pattern "心跳超时：$hbId" -Seconds 25
  if (-not $silent) { $silent = Get-Text }
  $results += Assert-Story 'Edge-12' '静置也报警（后台心跳）' @("Agent 心跳超时：$hbId", '已标记离线') $silent

  [void](Submit-Text -Text '/status')
  $text = Wait-Text -Pattern '系统状态：Agent' -Seconds 40
  if (-not $text) { $text = Get-Text }
  $results += Assert-Story 'Edge-13' '心跳超时计入离线' @('re:在线 [2-9]｜离线 [1-9]', '心跳阈值 4s') $text

  Show-Results -Results $results -Width 8 -Kind '场景' -Mode 'Edge'
  Assert-SkipBudget
  if (@($results | Where-Object { -not $_.Passed -and -not $_.Skipped }).Count -eq 0) { exit 0 }
  exit 3
}

if (-not ($All -or $ClearIdb -or $Edge -or $Watch -or $Eval)) {
  Write-Host '用法：-Do "<命令>" | -Watch "<正则>" | -All | -Tamper | -ClearIdb | -Edge'
  exit 2
}

# ---- 求值模式：页面上跑任意 JS（调试用；-EvalWait 秒后再跑一次，看副作用） ----
if ($Eval) {
  $expr = $Eval.Replace(';;', ';')
  $first = Eval-Js $expr -TimeoutSec 30
  Write-Host ("[eval#1] " + $first)
  if ($EvalWait -gt 0) {
    Start-Sleep -Seconds $EvalWait
    $second = Eval-Js $expr -TimeoutSec 30
    Write-Host ("[eval#2] " + $second)
  }
  exit 0
}
# ---- 守候模式：只读不提交，用来验「后台心跳」——页面不交互也该报警 ----
if ($Watch) {
  Write-Host "[守候] 不提交任何命令，最多等 $WatchSec 秒看 <<$Watch>>"
  $hit = $null
  $deadline = (Get-Date).AddSeconds($WatchSec)
  while ((Get-Date) -lt $deadline) {
    $now = Get-Text
    if ($now -match $Watch) { $hit = $now; break }
    Start-Sleep -Milliseconds 1200
  }
  if (-not $hit) { $hit = Get-Text }
  ($hit -split "`n") | Where-Object { $_ -match '\[告警\]|\[系统\]|\[人工\]' } | Select-Object -Last 6 |
    ForEach-Object { Write-Host "  $_" }
  if ($hit -match $Watch) { Write-Host '结论：守候期内出现（exit 0）'; exit 0 }
  Write-Host '结论：守候期内没出现（exit 3）'
  exit 3
}
# ---- 清库模式：抹掉持久层，回到 GENESIS 干净态 ----
if ($ClearIdb) {
  Write-Host '[清库] 删除 IndexedDB 库 apo-orchestrator'
  $expr = @'
(async () => new Promise((ok, bad) => {
  const rq = indexedDB.deleteDatabase('apo-orchestrator');
  rq.onsuccess = () => ok('deleted');
  rq.onerror = () => bad('删除失败');
  rq.onblocked = () => ok('blocked');
}))()
'@
  [void](Eval-Js $expr -TimeoutSec 30)
  Write-Host '[清库] 重载页面'
  [void](Eval-Js 'location.reload(); "reloading"' -TimeoutSec 10 -NoWait)
  Start-Sleep -Seconds 8
  $text = Wait-Text -Pattern '已从持久层恢复|GENESIS' -Seconds 40
  if (-not $text) { $text = Get-Text }
  ($text -split "`n") | Where-Object { $_ -match '校验|恢复|GENESIS' } | Select-Object -First 4 |
    ForEach-Object { Write-Host "  $_" }
  if ($text -match '注册表 0 项') { Write-Host '结论：干净态恢复（exit 0）'; exit 0 }
  Write-Host '结论：未见干净恢复（exit 3）'
  exit 3
}

# ---- 故事套件从干净态起步：上一轮 -Edge 会留下 a-hb 之类的探针 Agent，带着跑必然误判 ----
if ($All) {
  # 删库 → 重载 → 等就绪。重载期间旧执行上下文会失效（Eval 报 Illegal invocation），
  # 所以这里不用 Wait-Text，而是「重新取页面 + 重试读数」，把竞态挡在这一个循环里。
  try {
    # 别处页面还开着同一个库的连接时 deleteDatabase 会被 blocked（数据照样留着）。
    # 先把同源页面全关掉，只留一张干净的，再删库。
    $list = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 6
    foreach ($p in @($list | Where-Object { $_.type -eq 'page' -and $_.url -like 'http://localhost:8790*' })) {
      try { [void](Invoke-WebRequest -Method Get -TimeoutSec 5 -Uri "http://127.0.0.1:$Port/json/close/$($p.id)") } catch {}
    }
    Start-Sleep -Seconds 2
    [void](Invoke-WebRequest -Method Put -TimeoutSec 10 -Uri (
        "http://127.0.0.1:$Port/json/new?" + [uri]::EscapeDataString($Url)))
    Start-Sleep -Seconds 7
    $page = Get-Page -Port $Port -Url $Url
    [void](Eval-Js 'indexedDB.deleteDatabase("apo-orchestrator"); "cleared"' -TimeoutSec 20)
    Start-Sleep -Seconds 3
    [void](Eval-Js 'location.reload(); "reloading"' -TimeoutSec 10 -NoWait)
  } catch { Write-Host "[清场] 删库/重载请求异常：$($_.Exception.Message)" }
  $boot = ''
  for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Seconds 2
    try {
      $page = Get-Page -Port $Port -Url $Url
      $boot = Get-Text
      if ($boot -match '编排台就绪' -and $boot -match '注册表 0 项') { break }
    } catch { }
  }
  if ($boot -match '注册表 0 项') { Write-Host '[清场] 已清库重载：注册表 0 项' }
  else { Write-Host '[清场] 清库后仍有残留，断言可能受历史数据影响' }
}

# ---- 九条故事 ----
$results = @()
$text = Get-Text
# US-7 要证明的是「页面明确告知了 LLM 接入状态」，不是某一句固定措辞。
# T060 把「已接入」改成「已配置 … 可达性在首次请求时判定」，因为前者在本机一直是假的
# （Ollama 起源白名单 403）；断言于是必须跟着改——否则门禁在为一个已经修掉的错别字撑腰。
# 三档都要认：写入了默认配置 / 已按既有配置就绪 / 未接入（规则模式）。
$results += Assert-Story 'US-7' 'LLM 接入提示' @('re:LLM：(已写入本地 Ollama 配置|已按既有配置就绪|未接入，当前为规则模式|已接入本地 Ollama|已按既有配置接入)') $text

[void](Submit-Text -Text '/help')
$text = Wait-Text -Pattern 'APO 命令表（16）' -Seconds 30
$results += Assert-Story 'US-9' '命令面板（16 条）' @('APO 命令表（16）', '/audit [limit]', '/humanjoin') $text

# 六类角色着色：页面上出现过的 role class 至少两种，且 CSS 里六种颜色都在
$roles = Eval-Js @'
(() => {
  const seen = new Set();
  document.querySelectorAll('[class]').forEach(el => {
    String(el.className).split(/\s+/).forEach(c => { if (/^apo-role-/.test(c)) seen.add(c); });
  });
  const css = Array.from(document.querySelectorAll('style')).map(s => s.textContent).join('');
  const defined = ['system','orchestrator','business','discussion','alert','human']
    .filter(r => css.includes('.apo-role-' + r + '{'));
  return seen.size + '|' + defined.join(',');
})()
'@
$seenCount = [int]($roles -split '\|')[0]
$definedList = @((($roles -split '\|')[1]) -split ',' | Where-Object { $_ })
$results += [pscustomobject]@{
  Id      = 'US-9'
  Story   = '六类角色着色'
  Passed  = ($seenCount -ge 2 -and $definedList.Count -eq 6)
  Missing = "已出现 $seenCount 类；CSS 定义 $($definedList.Count) 类：$($definedList -join ',')"
}

[void](Submit-Text -Text '撰写技术方案：为跨模块调用链补充可观测埋点')
$text = Wait-Text -Pattern '任务已受理：撰写技术方案|能力暂无在线|任务已中止' -Seconds $WaitSec
if (-not $text) { $text = Get-Text }
if ($script:LlmUp) {
  $us1 = Assert-Story 'US-1' '多步编排闭环' @('任务已受理', '任务完成', '聚合交付') $text
  $results += $us1
  if (-not $us1.Passed) {
    Write-Host '[US-1 取证] 提交后页面上的角色行（末 12 条）：'
    ($text -split "`n" | Where-Object { $_ -match '^\[(主编排|系统|业务|研讨|告警|人工)\]' } | Select-Object -Last 12) |
      ForEach-Object { Write-Host "  $_" }
    Write-Host ("[US-1 取证] 预取计数：" + (Eval-Js 'sessionStorage.getItem("apoPrefetchStat") || "none"' -TimeoutSec 10))
    Write-Host ("[US-1 取证] 页面状态：" + (Eval-Js '[document.readyState, document.hidden, document.querySelectorAll("input").length].join("/")' -TimeoutSec 10))
  }
} else {
  # 没有本地模型时，规则模式会把能力标签退化成任务全文 → 必然「能力暂无在线 Agent」。
  # 这不是编排坏了，是语义解析缺席；如实跳过，别拿它当红也别当绿。
  $results += Skip-Story 'US-1' '多步编排闭环' ($script:LlmSkipWhy + '，任务只能走规则解析')
}
$results += Assert-Story 'US-8' '示例 Agent 参与' @('doc-agent', 'model-agent') $text
if ($script:LlmUp) {
  $results += Assert-Story 'US-7' 'LLM 语义解析' @('LLM 解析：本地 Ollama') $text
} else {
  $results += Skip-Story 'US-7' 'LLM 语义解析' $script:LlmSkipWhy
}

$stamp = [DateTimeOffset]::Now.ToUnixTimeSeconds()
$agentId = "a-$stamp"
[void](Submit-Text -Text "/register $agentId 测试Agent 撰写周报")
$t1 = Wait-Text -Pattern "Agent 已接入：$agentId" -Seconds 30
$results += Assert-Story 'US-2' '注册 Agent' @("Agent 已接入：$agentId") $t1

[void](Submit-Text -Text "/unload $agentId")
$t2 = Wait-Text -Pattern '卸载' -Seconds 30
$results += Assert-Story 'US-2' '卸载 Agent' @('已卸载') $t2

[void](Submit-Text -Text '/status')
$t3 = Wait-Text -Pattern '系统状态：Agent' -Seconds 30
$results += Assert-Story 'US-2' '心跳/系统状态' @('系统状态：Agent') $t3

[void](Submit-Text -Text '/task')
$t4 = Wait-Text -Pattern '任务列表（' -Seconds 30
$results += Assert-Story 'US-3' '任务树查询' @('任务列表（') $t4

[void](Submit-Text -Text '/abort task-999')
$t5 = Wait-Text -Pattern '任务不存在：task-999' -Seconds 30
$results += Assert-Story 'US-3' '中止越界守卫' @('任务不存在：task-999') $t5

# US-4：高风险任务挂起 → 告警 → /task 显示等待人工 → /approve 放行
# T043 起与模型无关：高风险判定先于能力匹配，能力缺口也先挂起问人——
# 规则模式下（能力标签退化成任务全文、无 Agent 认领）同样能走到挂起点。
# 批准后重新判定：补齐能力则执行完成，仍缺则如实中止（两种收尾都算通过）。
[void](Submit-Text -Text '高风险删除生产库')
$t6 = Wait-Text -Pattern 'HUMAN_REQUEST' -Seconds 60
$holdId = $null
if ($t6 -match 'HUMAN_REQUEST：任务 (task-\d+)') { $holdId = $Matches[1] }
$results += Assert-Story 'US-4' '高风险挂起' @('HUMAN_REQUEST', '未获人工批准不执行') $t6
if ($holdId) {
  [void](Submit-Text -Text "/task $holdId")
  $t7 = Wait-Text -Pattern '等待人工' -Seconds 30
  $results += Assert-Story 'US-4' '等待人工可见' @('[等待人工]') $t7
  [void](Submit-Text -Text "/approve $holdId")
  $t8 = Wait-Text -Pattern 'HUMAN_APPROVE' -Seconds 60
  $tail = if ($t8 -match '能力缺口仍未解除') { '能力缺口仍未解除' } else { '任务完成' }
  $results += Assert-Story 'US-4' '审批放行' @('HUMAN_APPROVE', $tail) $t8
} else {
  $results += [pscustomobject]@{ Id = 'US-4'; Story = '等待人工可见'; Passed = $false; Missing = '未能从告警里取到 task id' }
  $results += [pscustomobject]@{ Id = 'US-4'; Story = '审批放行'; Passed = $false; Missing = '同上' }
}

[void](Submit-Text -Text '/audit 3')
$t9 = Wait-Text -Pattern '审计链校验' -Seconds 30
$results += Assert-Story 'US-6' '审计查询' @('审计链校验：通过') $t9

[void](Eval-Js 'location.reload(); "reloading"' -TimeoutSec 10 -NoWait)
Start-Sleep -Seconds 8
$t10 = Wait-Text -Pattern '已从持久层恢复' -Seconds 40
$results += Assert-Story 'US-6' '刷新后恢复' @('已从持久层恢复', '注册表') $t10

Show-Results -Results $results -Width 6 -Kind '故事' -Mode 'All'
Assert-SkipBudget
if (@($results | Where-Object { -not $_.Passed -and -not $_.Skipped }).Count -eq 0) { exit 0 }
exit 3
