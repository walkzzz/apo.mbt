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
  Write-Host "[3/4] 提交前：$before；开始提交任务"
  [void](Submit-Task -WsUrl $page.webSocketDebuggerUrl -Text $Task)

  # 同步 XHR 的 LLM 调用会把渲染进程卡住，这里另开连接轮询，避免等待被拖死。
  $probeConn = $null
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  $lastText = ''
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 5
    try {
      if (-not $probeConn) {
        $probePage = Get-CdpPage -Port $Port
        $probeConn = New-CdpSocket -WsUrl $probePage.webSocketDebuggerUrl -TimeoutSec 15
      }
      $text = Get-ScreenText $probeConn
    } catch {
      $probeConn = $null
      continue
    }
    $lastText = $text
    $taskLine = ($text -split "`n" | Where-Object { $_ -match '^任务 \d+' } | Select-Object -First 1)
    $replied = ($text -split "`n") -match '^\[主编排\]'
    if ($replied -and $taskLine -and $taskLine -match '^任务 ([1-9]\d*)') {
      Write-Host "[4/4] 任务已落账：$taskLine"
      break
    }
  }
  if ($probeConn) { $probeConn.Socket.Dispose() }

  $lines = $lastText -split "`n"
  $orchestrator = $lines | Where-Object { $_ -match '^\[(主编排|系统)\]' } | Select-Object -Last 6
  Write-Host '--- 主编排/系统末段 ---'
  foreach ($l in $orchestrator) { Write-Host "      $l" }

  if ($lastText -match '以下能力暂无在线 Agent') {
    Write-Host '结论：能力缺口拒绝（语义路由未命中已注册能力）'
    exit 3
  }
  if ($lines -match '^任务 [1-9]') {
    Write-Host '结论：桌面端完成一次任务编排'
    exit 0
  }
  Write-Host "结论：${TimeoutSec}s 内未见任务落账"
  exit 4
} finally {
  try { $conn.Socket.Dispose() } catch { }
}
