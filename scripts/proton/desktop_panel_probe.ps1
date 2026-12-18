#requires -Version 7.0
<#
.SYNOPSIS
  APO 编排台桌面壳「分区注入」取证工具（T080）。

.DESCRIPTION
  在真壳里删掉右侧某一个 `section.apo-panel`（默认「审计日志」），用来回答一个
  自检回答不了的问题：**首屏判据在真壳上会不会红**。

  `desktop_smoke.ps1 -Selftest` 喂的是构造字符串——它证明「判据对该字符串有效」。
  真壳里同一段文本是由渲染器产出、落在具体 DOM 结构上的，中间隔着渲染路径。
  两者不是一回事，所以「半渲染」必须在真壳上验一次（D112）。

  这条注入**会破坏页面状态**，只用于取证；跑完必须重启壳。

.PARAMETER Port
  CDP 端口，默认 9223。

.PARAMETER Title
  要删掉的分区标题（对应 `section.apo-panel` 里的 `h3` 文本），默认「审计日志」。

.PARAMETER ShowPanels
  只列出分区标题，不删任何东西。

  退出码：0 删成功（或 -ShowPanels 列成功）/ 2 找不到该分区（判据与界面结构不一致）/ 1 连接或求值失败。
#>
[CmdletBinding()]
param([int]$Port = 9223, [string]$Title = '审计日志', [switch]$ShowPanels)

$ErrorActionPreference = 'Stop'

# 注意：这里不能叫 $list——参数 `-List` 与本变量同名时，PowerShell 会把
# `/json/list` 的返回数组塞进那个 switch 参数里（实测报「无法把 Object[] 转成
# SwitchParameter」）。同名变量与参数在 PowerShell 里是同一个名字空间。
$pageList = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 5
$page = $pageList | Where-Object { $_.type -eq 'page' } | Select-Object -First 1
if (-not $page) { throw "CDP $Port 上没有 page 目标（壳是否用 --remote-debugging-port=$Port 启动？）" }

$ws = [System.Net.WebSockets.ClientWebSocket]::new()
$cts = [System.Threading.CancellationTokenSource]::new()
$cts.CancelAfter([TimeSpan]::FromSeconds(30))
# `[void]` 不能省：ConnectAsync(...).GetAwaiter().GetResult() 会返回一个
# VoidTaskResult，不吞掉它就会跟着函数的返回值一起进管道，调用方拿到的
# `$ws` 就变成「VoidTaskResult + 结果」两项——**返回值被污染**（D113）。
[void]$ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $cts.Token).GetAwaiter().GetResult()

function Send-Json($obj) {
  $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 10 -Compress))
  [void]$ws.SendAsync([ArraySegment[byte]]::new($b), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cts.Token).GetAwaiter().GetResult()
}
function Recv-Json([int]$id) {
  $buf = New-Object byte[] 262144
  while ($true) {
    $sb = [Text.StringBuilder]::new()
    do {
      $r = $ws.ReceiveAsync([ArraySegment[byte]]::new($buf), $cts.Token).GetAwaiter().GetResult()
      [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Count))
    } while (-not $r.EndOfMessage)
    $m = $sb.ToString() | ConvertFrom-Json
    if ($m.id -eq $id) { return $m }
  }
}

function Invoke-Eval([string]$js) {
  Send-Json @{ id = 5; method = 'Runtime.evaluate'; params = @{ expression = $js; returnByValue = $true } }
  $r = Recv-Json 5
  if ($r.result.exceptionDetails) { throw "eval 失败：$($r.result.exceptionDetails.exception.description)" }
  return $r.result.result.value
}

$titles = Invoke-Eval "(() => [...document.querySelectorAll('section.apo-panel')].map(s => (s.querySelector('h3')?.innerText || '').trim()).join('|'))()"
if ($ShowPanels) {
  Write-Host "PANELS: $titles"
  $ws.Dispose()
  exit 0
}

# 注入用的 JS 拼进 here-string 时，**字符串要先算好再插**。
# 第一版写的是 `var want = " + (ConvertTo-Json $Title) + ";`——在双引号 here-string 里
# 那只是字面文本：`$Title` 会被展开，`(ConvertTo-Json …)` 不会。结果 want 变成一个
# 永远不相等的怪字符串，而 eval **照样成功**（它仍是合法 JS），于是报「找不到分区」，
# 找的原因还跟真实页面无关。工具自己的 bug 伪装成被测对象的结论，是这一轮第二个教训（D112）。
$wantJson = ConvertTo-Json $Title
$js = @"
(function () {
  var want = $wantJson;
  var panels = Array.prototype.slice.call(document.querySelectorAll('section.apo-panel'));
  var hit = null;
  for (var i = 0; i < panels.length; i++) {
    var h = panels[i].querySelector('h3');
    var t = h ? h.innerText.trim() : '';
    if (t === want) { hit = panels[i]; break; }
  }
  if (!hit) return 'NOT_FOUND:' + panels.length;
  hit.remove();
  return 'REMOVED:' + document.querySelectorAll('section.apo-panel').length;
})()
"@

$res = Invoke-Eval $js
$ws.Dispose()

if ("$res".StartsWith('NOT_FOUND')) {
  Write-Host "PANEL_NOT_FOUND: 标题「$Title」不在页面上（现有分区：$titles）"
  exit 2
}
Write-Host "PANEL_REMOVED: 「$Title」已从页面移除（剩余 $(("$res" -split ':')[1]) 个分区；壳需重启才能恢复）"
exit 0
