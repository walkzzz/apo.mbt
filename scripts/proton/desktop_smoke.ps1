#requires -Version 7.0
<#
.SYNOPSIS
  APO 编排台桌面端（Proton/CEF 打包产物）冒烟验收脚本。

.DESCRIPTION
  通过 Chrome DevTools Protocol 驱动已启动的打包应用：读取首屏、提交一条任务、
  轮询直至出现主编排回复，最后把关键行打到标准输出并给出退出码。

  前置条件（脚本会自己检查）：
    1. 打包应用已用 --remote-debugging-port=<Port> 启动；
    2. 若任务需要语义路由，本机 Ollama 必须在线，且 OLLAMA_ORIGINS 包含
       https://proton.localhost（CEF 页面源），否则 Javascript 侧请求会被 403 挡掉。

.PARAMETER Port
  CDP 端口，默认 9222。

.PARAMETER Task
  要提交的任务文本；留空则只做只读探针（首屏 + Agent 列表）。

.PARAMETER TimeoutSec
  等待任务完成的秒数，默认 180。

.EXAMPLE
  pwsh -File scripts/proton/desktop_smoke.ps1 -Probe
  pwsh -File scripts/proton/desktop_smoke.ps1 -Task "对两个模块的技术方案做交叉评审，指出分歧并汇总"
#>
[CmdletBinding()]
param(
  [int]$Port = 9222,
  [string]$Task = '',
  [int]$TimeoutSec = 180,
  [switch]$Probe
)

$ErrorActionPreference = 'Stop'

function Get-CdpPage {
  param([int]$Port)
  $list = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 5
  $page = $list | Where-Object { $_.type -eq 'page' } | Select-Object -First 1
  if (-not $page) { throw "CDP 端口 $Port 上没有 page 目标（应用是否用 --remote-debugging-port=$Port 启动？）" }
  return $page
}

function New-CdpSocket {
  param([string]$WsUrl, [int]$TimeoutSec = 30)
  $ws = [System.Net.WebSockets.ClientWebSocket]::new()
  $cts = [System.Threading.CancellationTokenSource]::new()
  $cts.CancelAfter([TimeSpan]::FromSeconds($TimeoutSec))
  $ws.ConnectAsync([Uri]$WsUrl, $cts.Token).GetAwaiter().GetResult()
  return @{ Socket = $ws; Token = $cts.Token }
}

function Send-Cdp {
  param($Conn, [hashtable]$Message)
  $json = $Message | ConvertTo-Json -Depth 10 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  # SendAsync 返回 Task<VoidTaskResult>，不吞掉它会把无害的返回值打到标准输出里。
  [void]$Conn.Socket.SendAsync([ArraySegment[byte]]::new($bytes),
    [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $Conn.Token).GetAwaiter().GetResult()
}

function Receive-Cdp {
  param($Conn, [int]$MessageId = 0)
  $buffer = New-Object byte[] 524288
  while ($true) {
    $sb = [System.Text.StringBuilder]::new()
    do {
      $res = $Conn.Socket.ReceiveAsync([ArraySegment[byte]]::new($buffer), $Conn.Token).GetAwaiter().GetResult()
      if ($res.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) { throw 'CDP 连接被对端关闭' }
      [void]$sb.Append([Text.Encoding]::UTF8.GetString($buffer, 0, $res.Count))
    } while (-not $res.EndOfMessage)
    $msg = $sb.ToString() | ConvertFrom-Json
    if ($MessageId -eq 0 -or $msg.id -eq $MessageId) { return $msg }
  }
}

# 页面内表达式统一走这里，避免手工拼 JSON 转义出错。
function Invoke-CdpEval {
  param($Conn, [string]$Expression, [switch]$FireAndForget, [int]$TimeoutSec = 30)
  $msg = @{
    id     = 41
    method = 'Runtime.evaluate'
    params = @{ expression = $Expression; returnByValue = $true; awaitPromise = $true }
  }
  Send-Cdp $Conn $msg
  if ($FireAndForget) { return $null }
  $reply = Receive-Cdp $Conn 41
  if ($reply.result.exceptionDetails) {
    throw "页面表达式抛错：$($reply.result.exceptionDetails.exception.description)"
  }
  return $reply.result.result.value
}

function Get-ScreenText {
  param($Conn)
  return (Invoke-CdpEval $Conn 'document.body.innerText' -TimeoutSec 30)
}

# 只取「提交之后新增」的消息（T060）。
#
# 为什么必须切：原来拿整页 innerText 判终态，于是**上一轮留在屏幕上的缺口消息**
# 会把这一轮的成功判成失败——实测一次跑完 `任务已受理 / 任务完成：task-5` 的编排，
# 因为更早那条 `以下能力暂无在线 Agent` 还在消息流里，脚本照样 exit 3。
# 判据错在「把屏幕上的旧账当成这一次的结果」。
#
# 为什么按 `.apo-line` 切片而不是切整页文本：整页 innerText 的顺序是
# 头部 → 消息流 → 输入区 → 侧栏，而侧栏在提交后也会刷新。第一次实现用「整页最后一行」
# 当锚点，锚点正好落在侧栏里，于是本轮新消息全被切掉，240s 后报「本轮没有任何新增消息」。
# 实测教训：锚点必须取在**消息流这个容器**里，而不是整页。
function Get-MessageCount {
  param($Conn)
  return [int](Invoke-CdpEval $Conn 'document.querySelectorAll(".apo-line").length' -TimeoutSec 20)
}

function Get-DeltaText {
  param($Conn, [int]$Base)
  $expr = '(()=>{const n=[...document.querySelectorAll(".apo-line")];' +
  'return n.slice(' + $Base + ').map(e=>e.innerText).join("\n")})()'
  return [string](Invoke-CdpEval $Conn $expr -TimeoutSec 20)
}

function Submit-Task {
  param([string]$WsUrl, [string]$Text)
  # 两步必须分开：框架的 input 处理是异步的（派发后要等一次重渲染），
  # 同一次 evaluate 里赋值+派发+点击会读到旧模型（输入为空 → 点击无效）。
  $payload = $Text | ConvertTo-Json -Compress
  $setExpr = @"
(() => {
  const input = document.querySelector('input');
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  setter.call(input, $payload);
  input.dispatchEvent(new Event('input', { bubbles: true }));
  return 'typed';
})()
"@
  $typeConn = New-CdpSocket -WsUrl $WsUrl -TimeoutSec 15
  try {
    Send-Cdp $typeConn @{ id = 42; method = 'Runtime.evaluate'; params = @{ expression = $setExpr; returnByValue = $true } }
    [void](Receive-Cdp $typeConn 42)
  } finally {
    try { $typeConn.Socket.Dispose() } catch { }
  }
  Start-Sleep -Milliseconds 250

  # 同步 XHR 的 LLM 调用会把渲染进程卡住：点击发完就走，不等返回。
  $conn = New-CdpSocket -WsUrl $WsUrl -TimeoutSec 10
  try {
    Send-Cdp $conn @{
      id     = 43
      method = 'Runtime.evaluate'
      params = @{ expression = "document.querySelector('button').click(); 'clicked'"; returnByValue = $true }
    }
    Start-Sleep -Milliseconds 500
  } finally {
    try { $conn.Socket.Dispose() } catch { }
  }
  return 'submitted'
}

# ---- 主流程 ----------------------------------------------------------------

$page = Get-CdpPage -Port $Port
Write-Host "[1/4] 已连上页面：$($page.title) — $($page.url)"

$conn = New-CdpSocket -WsUrl $page.webSocketDebuggerUrl -TimeoutSec 60
try {
  $first = Get-ScreenText $conn
  $head = ($first -split "`n" | Select-Object -First 3) -join ' | '
  Write-Host "[2/4] 首屏：$head"

  $restored = ($first -split "`n" | Where-Object { $_ -match '已从持久层恢复' } | Select-Object -First 1)
  if ($restored) { Write-Host "      持久层：$restored" }

  if ($Probe -or [string]::IsNullOrWhiteSpace($Task)) {
    $agents = ($first -split "`n" | Where-Object { $_ -match '身份码' })
    Write-Host "[3/4] 已注册 Agent：$($agents.Count) 个"
    foreach ($a in $agents) { Write-Host "      $a" }
    Write-Host '[4/4] 只读探针结束（未提交任务）'
    exit 0
  }

  $before = ($first -split "`n" | Where-Object { $_ -match '^任务 ' } | Select-Object -First 1)
  # 提交前的任务计数与消息条数：两条基线都要，缺一条就可能被上一轮的数字冒充。
  $countBefore = 0
  if ($before -match '^任务 (\d+)') { $countBefore = [int]$Matches[1] }
  $lineBase = Get-MessageCount $conn
  Write-Host "[3/4] 提交前：$before；消息 ${lineBase} 条；开始提交任务"
  [void](Submit-Task -WsUrl $page.webSocketDebuggerUrl -Text $Task)

  # 同步 XHR 的 LLM 调用会把渲染进程卡住，这里另开连接轮询，避免等待被拖死。
  $probeConn = $null
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  $lastText = ''
  $lastDelta = ''
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 5
    try {
      if (-not $probeConn) {
        $probePage = Get-CdpPage -Port $Port
        $probeConn = New-CdpSocket -WsUrl $probePage.webSocketDebuggerUrl -TimeoutSec 15
      }
      $text = Get-ScreenText $probeConn
      $lastDelta = Get-DeltaText -Conn $probeConn -Base $lineBase
    } catch {
      $probeConn = $null
      continue
    }
    $lastText = $text
    $taskLine = ($text -split "`n" | Where-Object { $_ -match '^任务 \d+' } | Select-Object -First 1)
    $countNow = 0
    if ($taskLine -match '^任务 (\d+)') { $countNow = [int]$Matches[1] }
    $accepted = $lastDelta -match '任务已受理'
    $done = $lastDelta -match '任务完成'
    if (($accepted -or $done) -and $countNow -gt $countBefore) {
      Write-Host "[4/4] 任务已落账：$taskLine"
      break
    }
  }
  if ($probeConn) { $probeConn.Socket.Dispose() }

  # 末段与结论都只看本轮增量：全页面文本里躺着上一轮的历史，用它判终态必然误判。
  $lines = $lastDelta -split "`n"
  $orchestrator = $lines | Where-Object { $_ -match '^\[(主编排|系统|告警)\]' } | Select-Object -Last 8
  Write-Host '--- 本轮新增（主编排/系统/告警）末段 ---'
  if (-not $orchestrator) { Write-Host '      （本轮没有任何新增消息）' }
  foreach ($l in $orchestrator) { Write-Host "      $l" }

  # 判据只用「Delta 里有没有这个词」：`($lines -match ...).Count` 在空串上会得到 1
  # （PowerShell 对 $false 取 .Count 也是 1），那种写法会把超时误判成成功。
  if ($lastDelta -match '任务已受理' -or $lastDelta -match '任务完成') {
    Write-Host '结论：桌面端完成一次任务编排'
    # 混合事实不能压成一句：同一轮里完全可能「有一条请求失败降级」而「另一条解析成功」。
    # T061 实测就是这样——先打了降级告警，随后 task-23 的受理行写着「LLM 解析：本地 Ollama（qwen3:8b）」，
    # 而旧写法只要命中告警就宣布「未参与」，把真参与了说成没参与。先认成功证据，失败只作附注。
    $llmHit = [regex]::Match($lastDelta, 'LLM 解析：([^）\r\n]+）)')
    if ($llmHit.Success) {
      Write-Host "      LLM 已参与：$($llmHit.Groups[1].Value.Trim())"
      # 判「真降级」只能认降级文案的专属句（T062）：慢提示里写着「不是降级」，
      # 用「降级」两个字当关键词会把「慢」和「坏」一起算进去，又是一句盖两件事。
      if ($lastDelta -match '本条任务按规则解析') {
        Write-Host '      同轮混合：另有请求真失败后按规则解析，但至少有一次真实模型解析'
      }
    }
    elseif ($lastDelta -match '本条任务按规则解析') {
      Write-Host '      LLM 未参与：请求失败后按规则解析（原因见上面告警）'
    }
    elseif ($lastDelta -match '不是降级') {
      Write-Host '      LLM 未参与本轮：模型只在「慢」这一档（超时后转同步通道也没等到结果）'
    }
    else {
      Write-Host '      LLM 未参与：本轮没有解析来源标记，走的是规则模式'
    }
    exit 0
  }
  if ($lastDelta -match '以下能力暂无在线 Agent') {
    Write-Host '结论：能力缺口拒绝（语义路由未命中已注册能力）'
    exit 3
  }
  Write-Host "结论：${TimeoutSec}s 内本轮未见任务受理"
  exit 4
} finally {
  try { $conn.Socket.Dispose() } catch { }
}
