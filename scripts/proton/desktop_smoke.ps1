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

.PARAMETER TimeoutProbe
  T065：验「预取超时之后不再进同步通道」。做法是把 `?llm_timeout=500` 写进 URL
  （`prefetch_timeout_ms()` 每次提交任务时才读），再提交一条任务，然后每 300ms
  测一次 CDP 往返：进了同步通道的主线程会整段冻住（冷启动实测 187 秒），
  没进则每次都是毫秒级。**判据是往返耗时与专属文案，不是「看起来没卡」**。
  退出码：0 成立 / 1 主线程被占住（同步通道还在参与）/ 3 本轮验不到（模型比
  500ms 还快）/ 4 拒绝下结论：`desktop-dist\apo\apo.exe` 比源码旧，先重新打包。

.EXAMPLE
  pwsh -File scripts/proton/desktop_smoke.ps1 -Probe
  pwsh -File scripts/proton/desktop_smoke.ps1 -Task "对两个模块的技术方案做交叉评审，指出分歧并汇总"
  pwsh -File scripts/proton/desktop_smoke.ps1 -Task "撰写技术方案" -TimeoutProbe
#>
[CmdletBinding()]
param(
  [int]$Port = 9222,
  [string]$Task = '',
  [int]$TimeoutSec = 180,
  # D126：整页渲染要多久，不该由「CDP 端口通没通」来担保。
  # 默认 12 秒是实测上限（冷启动约 1-3 秒出首屏）；负向实验可以调小到 0.3 验证「等不到仍红」。
  [double]$FirstScreenWaitSec = 12,
  [switch]$Probe,
  [switch]$TimeoutProbe,
  [switch]$CollabProbe,
  [switch]$Selftest
)

$ErrorActionPreference = 'Stop'

# 产物新鲜度：探针的结论只对「这一份产物」成立（D77）。
# 踩过的坑：apo.exe 还在跑的时候，package.sh 复制产物要 rename 旧目录，
# 拿到 Access is denied、rc=1；而命令拼成一行时错误行被 Select-Object 挤掉、
# $LASTEXITCODE 又被后面那条命令覆盖——于是我以为打包成功，实际跑的是上一版，
# 读完“正向却冻结 3541ms”去查引擎，而代码根本没进去。
# 所以这里先硬断言一次，宁可 exit 4 也不要拿旧产物下结论。
function Assert-FreshArtifact {
  $exe = Join-Path $PSScriptRoot '..\..\desktop-dist\apo\apo.exe'
  if (-not (Test-Path -LiteralPath $exe)) { return }
  $exeTime = (Get-Item -LiteralPath $exe).LastWriteTimeUtc
  foreach ($rel in @('shell\app\app.mbt', 'shell\js\js.mbt', 'shell\ui\ui.mbt')) {
    $p = Join-Path $PSScriptRoot "..\..\$rel"
    if (-not (Test-Path -LiteralPath $p)) { continue }
    if ((Get-Item -LiteralPath $p).LastWriteTimeUtc -gt $exeTime) {
      Write-Host "结论：desktop-dist\apo\apo.exe 比 $rel 旧——先重新打包（打包前务必关掉正在运行的 apo.exe，否则 rename 会 Access denied）"
      exit 4
    }
  }
}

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
  # `[void]` 不能省（D113）：ConnectAsync(...).GetAwaiter().GetResult() 返回
  # VoidTaskResult，不吞掉它就会跟着 `return @{...}` 一起进管道——调用方拿到的
  # `$conn` 于是变成「VoidTaskResult + 哈希表」两项。`$conn.Socket` 还能取出值
  # （PowerShell 会做成员枚举），所以它一直没红；但那是运气，不是接口。
  [void]$ws.ConnectAsync([Uri]$WsUrl, $cts.Token).GetAwaiter().GetResult()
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

# DOM 就绪闸（D109）：「CDP 已经列出页面」不等于「页面已经把 DOM 交出来」。
#
# 踩过的坑：`/json/list` 里 page 目标已经在列（CEF 已建帧），此时
# `Runtime.evaluate 'document.body.innerText'` 抛
# `TypeError: Cannot read properties of null (reading 'innerText')`，
# 探针判红、退出码 1——**这不是证据，是竞态**。同一条命令立刻重跑就绿。
#
# 偶发红比没有门禁更坏：它训练人「红了就重跑」，而下一次真红也会被当偶发。
# 所以先等 body 出现、readyState 离开 loading，再看内容。
# 反过来，等不到就**照样判红**——真白屏不能被这个闸放过。
function Wait-DomReady {
  param($Conn, [int]$TimeoutSec = 15)
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  while ((Get-Date) -lt $deadline) {
    $st = Invoke-CdpEval $Conn 'document.body ? (document.readyState + ":" + document.body.childElementCount) : "null"' -TimeoutSec 10
    if ($st -and $st -ne 'null' -and -not "$st".StartsWith('loading:')) { return $st }
    Start-Sleep -Milliseconds 200
  }
  throw "页面 ${TimeoutSec} 秒内没交出 body / 一直停在 loading（真白屏，不是竞态）"
}

# 首屏判据（D111）：只读探针原本只数「身份码」行，一个白屏会被读成「0 个 Agent」并**正常退出 0**。
#
# 「0 个 Agent」本来就是一个合理读数（新 profile 就是这样），所以它不会响——
# 这正是假绿最爱的形状：结论和真结论长得一模一样。
#
# 判据只问「骨架在不在」，不数内容多少：
#   1) 非空（全是空白也算空）
#   2) 顶栏标识「APO 编排台」
#   3) 顶栏计数「任务 N」
#   4) 顶栏计数「消息 N」
#   5) 四个分区标题齐全（Agent 列表 / 任务树 · 状态 / 协同组 / 审计日志）
# 故意**不**判「Agent 有几个、审计几条、任务几条」——那是被测状态，不是界面有没有渲染。
# 通过返回 $null，否则返回第一处不成立的原因（一句话）。
function Test-FirstScreen {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return '首屏为空（页面交出了 body，但一个字也没有）' }
  $lines = $Text -split "`n"
  if (-not ($lines | Where-Object { $_ -match 'APO\s*编排台' })) { return '缺顶栏标识「APO 编排台」' }
  if (-not ($lines | Where-Object { $_ -match '^任务\s+\d+' })) { return '缺顶栏计数「任务 N」' }
  if (-not ($lines | Where-Object { $_ -match '^消息\s+\d+' })) { return '缺顶栏计数「消息 N」' }
  $sections = @('Agent\s*列表', '任务树\s*/\s*状态', '协同组', '审计日志')
  foreach ($re in $sections) {
    if (-not ($lines | Where-Object { $_ -match $re })) { return "缺分区（匹配 /$re/）" }
  }
  return $null
}

# 首屏判据的自检（`-Selftest`）：正样本取自真实首屏（T079 用 CDP 抓的全文骨架），
# 负样本是五种「看着像页面、其实没渲染」的形状。**不需要壳**，所以它比 CDP 探针更早、
# 更便宜地证明「这条判据会红」——一条永远不会红的判据，加了等于没加。
if ($Selftest) {
  $full = @(
    'APO 编排台'
    '任务 0'
    '消息 3'
    '[系统]APO 编排台就绪。输入任务文本开始协同，或以 / 开头执行管理命令（/help 查看命令表）。'
    '提交'
    'Agent 列表（在线状态）'
    '已注册 Agent（4）：'
    'doc-agent（文档Agent）能力 [撰写技术方案,撰写评审文档] 身份码 G185-AG-836a'
    '任务树 / 状态'
    '任务列表（12 个根任务）：'
    '「撰写技术方案」（task-1）[已完成]'
    '协同组'
    '当前无进行中的协同组（研讨拓扑任务执行时建立协同组）'
    '审计日志'
    '审计链校验：通过（共 215 条，显示最近 20 条）'
  ) -join "`n"
  $noAudit = ($full -split "`n" | Where-Object { $_ -notmatch '审计' }) -join "`n"
  $cases = @(
    @{ name = '正样本：真实首屏骨架通过'; text = $full; pass = $true }
    @{ name = '负向①空串判红'; text = ''; pass = $false }
    @{ name = '负向②只有空白判红'; text = "`n   `n`t`n"; pass = $false }
    @{ name = '负向③只剩标题判红'; text = 'APO 编排台'; pass = $false }
    @{ name = '负向④缺「审计日志」分区判红'; text = $noAudit; pass = $false }
    @{ name = '负向⑤HTML 源码片段（未渲染）判红'; text = '<div id="app"></div>'; pass = $false }
  )
  $pass = 0
  foreach ($c in $cases) {
    $why = Test-FirstScreen $c.text
    $gotPass = ($null -eq $why)
    if ($gotPass -eq $c.pass) {
      $pass++
      Write-Host "  ✓ $($c.name)"
    } else {
      $detail = if ($null -eq $why) { '通过了' } else { "判红：$why" }
      Write-Host "  ✗ $($c.name)——期望 $(if ($c.pass) { '通过' } else { '判红' })，实际${detail}"
    }
  }
  Write-Host "SELFTEST: firstscreen ${pass}/$($cases.Count)"
  if ($pass -eq $cases.Count) { exit 0 } else { exit 1 }
}

# 「同步通道被用过几次」（T066）。
#
# 页面把每次 `prefetch_stat("sync")` 累加进 sessionStorage 的 apoPrefetchStat，
# 而装配层只在「引擎真的调了 self.llm」时才记这一笔。所以这个数字是**事实**，
# 不是文案——页面上写「没走同步通道」是承诺，计数差为 0 才是证据。
# 用差值而不是绝对值：sessionStorage 在这场会话里是累积的，绝对值会被上一次跑动污染。
function Get-SyncCount {
  param($Conn)
  try {
    $raw = Invoke-CdpEval $Conn "(() => { try { const s = JSON.parse(sessionStorage.getItem('apoPrefetchStat') || '{}'); return String(s.sync || 0); } catch (e) { return '0'; } })()" -TimeoutSec 10
    if ("$raw" -match '^\d+$') { return [int]"$raw" }
  } catch { }
  return 0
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

if ($TimeoutProbe) { Assert-FreshArtifact }
if ($CollabProbe) { Assert-FreshArtifact }
$page = Get-CdpPage -Port $Port
Write-Host "[1/4] 已连上页面：$($page.title) — $($page.url)"

$conn = New-CdpSocket -WsUrl $page.webSocketDebuggerUrl -TimeoutSec 60
try {
  $domState = Wait-DomReady $conn
  if ($domState -notmatch '^complete:') { Write-Host "      页面状态：$domState（已交出 body，未到 complete，继续）" }

  # D126（T086）：CDP 端口就绪 ≠ 页面就绪；`readyState` 不 loading 也 ≠ 首屏渲染完。
  # 应用自己的占位符「正在加载 APO 编排台…」同时满足前两者，于是在机器负载高的时候，
  # 探针会拍到占位符，把「缺顶栏计数」报成红——而 2 秒后那个页面是完全正常的。
  # 实测：T086 第二轮全量门禁就是这么红的（同一份产物、同一份源码、指纹一致，第一遍绿）。
  #
  # 判据（D111 的 Test-FirstScreen）一个字没改，改的是**什么时候去问它**：
  # 不成立就再等 250ms 再看，直到成立或超时。超时仍不成立才红，并把「等了多久、
  # 最后缺哪一条」一起报出来——否则「等不到」与「判据不成立」会读成同一件事。
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $first = Get-ScreenText $conn
  $why = Test-FirstScreen $first
  while ($why -and $sw.Elapsed.TotalSeconds -lt $FirstScreenWaitSec) {
    Start-Sleep -Milliseconds 250
    $first = Get-ScreenText $conn
    $why = Test-FirstScreen $first
  }
  $fsWaited = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  $head = ($first -split "`n" | Select-Object -First 3) -join ' | '
  Write-Host "[2/4] 首屏：$head"
  # 「等了多久」要打出来：一次等 3 秒是竞态，每次都等 3 秒是启动慢——两件事都该被看见，
  # 但都不该被同一条判据判成红。
  if (-not $why -and $fsWaited -ge 0.3) {
    Write-Host "      首屏在 ${fsWaited}s 时成立（CDP 就绪 ≠ 页面就绪，D126）"
  }

  # D111：读到了字，不等于界面渲染了。判据不过就判红、不往下走——
  # 否则「Agent 0 个」「持久层没读到」会被当成正常读数（白屏的读数与空配置一模一样）。
  if ($why) {
    Write-Host "[3/4] 首屏判据不成立：$why（等了 ${fsWaited}s / 上限 ${FirstScreenWaitSec}s）"
    Write-Host '[4/4] 判红：首屏不像编排台，因此不做任何「读数」'
    exit 1
  }

  $restored = ($first -split "`n" | Where-Object { $_ -match '已从持久层恢复' } | Select-Object -First 1)
  if ($restored) { Write-Host "      持久层：$restored" }

  # `-CollabProbe` 自带默认任务文本（「评审方案」），所以「没给 -Task」不能把它
  # 提前送进只读分支——这条分支的顺序本身就是一次判据：先判「有没有活要干」，
  # 再判「干哪一条」。
  if (-not $CollabProbe -and ($Probe -or [string]::IsNullOrWhiteSpace($Task))) {
    $agents = ($first -split "`n" | Where-Object { $_ -match '身份码' })
    Write-Host "[3/4] 已注册 Agent：$($agents.Count) 个"
    foreach ($a in $agents) { Write-Host "      $a" }
    Write-Host '[4/4] 只读探针结束（未提交任务）'
    exit 0
  }

  if ($CollabProbe) {
    # T069 专项：超时之后的**研讨轮次**会不会再把界面冻一次。
    #
    # 为什么这条要单开一个探针：`-TimeoutProbe` 提交的是单 Agent 任务，走到解析
    # 就结束了，压根进不了研讨。T068 修的是「抑制只顶了一次」——解析按规则走了，
    # 讨论轮次里的收敛判断却还会同步调一次模型。引擎层已经有计数为 0 的用例，
    # 但「引擎说没调」和「界面真的没卡」是两件事，中间隔着装配层与浏览器。
    #
    # 判据里必须有 `sawCollab`：没有它，一个「根本没进研讨」的单 Agent 流程会被
    # 读成「研讨不冻」——绿得毫无意义（T068 的教训：范围外的绿）。
    $wsUrlC = $page.webSocketDebuggerUrl
    $collabTask = if ([string]::IsNullOrWhiteSpace($Task)) { '评审方案' } else { $Task }
    Write-Host '[3/5] 研讨探针：注入 500ms 预取超时，再注册两个「评审方案」Agent'
    [void](Invoke-CdpEval $conn "(() => { history.replaceState({}, '', '/?llm_timeout=500'); return location.search; })()" -TimeoutSec 15)
    # 注册命令是本地同步操作（不经 LLM），两步之间只留一次重渲染的时间。
    #
    # 先 `/unload` 再 `/register`：持久层恢复回来的 Agent 会因心跳过期被判离线
    # （这是对的——页面重启后没人给它发心跳），而 `/register` 对同 id 会报
    # DuplicateRegistration。于是第二次跑探针时，「能力暂无在线 Agent」会把
    # 整个研讨流程挡在门外，探针报缺席——缺席的原因跟被测的缺陷毫无关系。
    # 卸载失败（本来就不存在）不算错，探针不判这两条命令的成败。
    [void](Submit-Task -WsUrl $wsUrlC -Text '/unload a-1')
    Start-Sleep -Milliseconds 400
    [void](Submit-Task -WsUrl $wsUrlC -Text '/unload a-2')
    Start-Sleep -Milliseconds 400
    [void](Submit-Task -WsUrl $wsUrlC -Text '/register a-1 评审员A 评审方案')
    Start-Sleep -Milliseconds 700
    [void](Submit-Task -WsUrl $wsUrlC -Text '/register a-2 评审员B 评审方案')
    Start-Sleep -Milliseconds 700

    $lineBaseC = Get-MessageCount $conn
    $syncBaseC = Get-SyncCount $conn
    Write-Host "[4/5] 提交「${collabTask}」（预期走 CrossCheck 研讨）；消息基线 ${lineBaseC} 条"
    [void](Submit-Task -WsUrl $wsUrlC -Text $collabTask)

    $worstC = 0
    $samplesC = 0
    $sawSuppress = $false
    $sawCollab = $false
    $sawDone = $false
    $deltaC = ''
    $deadlineC = (Get-Date).AddSeconds(25)
    while ((Get-Date) -lt $deadlineC) {
      $swC = [Diagnostics.Stopwatch]::StartNew()
      try {
        $probePageC = Get-CdpPage -Port $Port
        $pcC = New-CdpSocket -WsUrl $probePageC.webSocketDebuggerUrl -TimeoutSec 10
        try {
          [void](Invoke-CdpEval $pcC 'document.querySelectorAll(".apo-line").length' -TimeoutSec 8)
          $swC.Stop()
          $samplesC++
          if ($swC.ElapsedMilliseconds -gt $worstC) { $worstC = [int]$swC.ElapsedMilliseconds }
          $deltaC = Get-DeltaText -Conn $pcC -Base $lineBaseC
        } finally {
          try { $pcC.Socket.Dispose() } catch { }
        }
      } catch {
        # 连不上/超时也是「被占住」的一种形态。
        $swC.Stop()
        $samplesC++
        if ($swC.ElapsedMilliseconds -gt $worstC) { $worstC = [int]$swC.ElapsedMilliseconds }
      }
      if ($deltaC -match 'LLM 在限时内没有返回') { $sawSuppress = $true }
      if ($deltaC -match '协同组已建立') { $sawCollab = $true }
      if ($deltaC -match '【a-1】' -or $deltaC -match '【a-2】') { $sawCollab = $true }
      if ($deltaC -match '任务完成') { $sawDone = $true }
      if ($sawSuppress -and $sawCollab -and $samplesC -ge 3) { break }
      Start-Sleep -Milliseconds 300
    }

    # 还原诊断值，别留给下一个人（与超时探针同一处置）。
    [void](Invoke-CdpEval $conn "(() => { history.replaceState({}, '', '/'); return location.search; })()" -TimeoutSec 15)

    $syncDeltaC = (Get-SyncCount $conn) - $syncBaseC
    $llmTaggedC = $deltaC -match 'LLM 解析：'
    $suppressMark = if ($sawSuppress) { '是' } else { '否' }
    $collabMark = if ($sawCollab) { '是' } else { '否' }
    $doneMark = if ($sawDone) { '是' } else { '否' }
    Write-Host "      采样 ${samplesC} 次，最慢往返 ${worstC}ms；抑制文案：${suppressMark}；进过研讨：${collabMark}；任务完成：${doneMark}；同步通道 ${syncDeltaC} 次"
    if ($sawCollab) {
      $collabLine = ($deltaC -split "`n" | Where-Object { $_ -match '协同组已建立|【a-[12]】' } | Select-Object -First 1)
      if ($collabLine) { Write-Host "      研讨痕迹：$($collabLine.Trim())" }
    }

    # 判据顺序同超时探针：先硬读数（主线程有没有被占住），再缺席判定，最后看文案与计数。
    if ($worstC -ge 3000) {
      Write-Host "结论：研讨阶段主线程被占住了 ${worstC}ms——协同轮次仍在走同步通道"
      exit 1
    }
    if (-not $sawSuppress) {
      Write-Host '结论：没有出现「LLM 在限时内没有返回」——预取没超时，抑制没生效，本轮验不到（缺席）'
      exit 3
    }
    if (-not $sawCollab) {
      # 这条缺席比上一条更要紧：没进研讨就谈不上「研讨不冻」，
      # 报绿等于拿单 Agent 的证据替研讨背书。
      Write-Host '结论：本轮没有进研讨（未见协同组/发言痕迹）——不能拿单 Agent 的读数替研讨背书（缺席）'
      exit 3
    }
    if ($llmTaggedC) {
      Write-Host '结论：研讨轮次里出现了「LLM 解析：」——超时后仍在走同步通道'
      exit 1
    }
    if ($syncDeltaC -gt 0) {
      Write-Host "结论：研讨期间引擎仍调了同步通道 ${syncDeltaC} 次（主线程这次没被测到卡，不代表没进去）"
      exit 1
    }
    Write-Host '结论：超时之后研讨轮次也没再进同步通道（主线程全程毫秒级响应）'
    $doneFlag = if ($sawDone) { '1' } else { '0' }
    Write-Host "COLLAB_PROBE: ok worst=${worstC}ms samples=${samplesC} sync=${syncDeltaC} collab=yes done=${doneFlag}"
    exit 0
  }

  if ($TimeoutProbe) {
    # T065 专项：超时之后到底冻不冻界面。
    # 为什么不看文案就下结论：文案和「主线程有没有被占住」是两件事——旧实现照样会打印
    # 一句慢提示，然后把界面冻 187 秒。所以这里量的是 CDP 往返耗时。
    $wsUrl = $page.webSocketDebuggerUrl
    $lineBaseT = Get-MessageCount $conn
    Write-Host "[3/4] 超时探针：把预取超时改成 500ms（只改数字，判定逻辑不变）"
    [void](Invoke-CdpEval $conn "(() => { history.replaceState({}, '', '/?llm_timeout=500'); return location.search; })()" -TimeoutSec 15)

    # T066：同步通道的基线。差值才是「这一轮用没用过」——绝对值是累积的。
    $syncBase = Get-SyncCount $conn
    [void](Submit-Task -WsUrl $wsUrl -Text $Task)
    Start-Sleep -Milliseconds 300

    # 从这一刻起，每次 evaluate 的往返耗时就是「冻没冻」的直接读数。
    $worst = 0
    $samples = 0
    $deadlineT = (Get-Date).AddSeconds(12)
    $sawTimeout = $false
    while ((Get-Date) -lt $deadlineT) {
      $sw = [Diagnostics.Stopwatch]::StartNew()
      $probePage = Get-CdpPage -Port $Port
      $pc = New-CdpSocket -WsUrl $probePage.webSocketDebuggerUrl -TimeoutSec 10
      try {
        $m = Invoke-CdpEval $pc 'document.querySelectorAll(".apo-line").length' -TimeoutSec 8
        $sw.Stop()
        $samples++
        if ($sw.ElapsedMilliseconds -gt $worst) { $worst = [int]$sw.ElapsedMilliseconds }
        $deltaT = Get-DeltaText -Conn $pc -Base $lineBaseT
        if ($deltaT -match 'LLM 在限时内没有返回') { $sawTimeout = $true }
      } catch {
        # 连不上/超时也是「被占住」的一种形态，按一次很长的往返记账。
        $samples++
        if ($sw.ElapsedMilliseconds -gt $worst) { $worst = [int]$sw.ElapsedMilliseconds }
      } finally {
        try { $pc.Socket.Dispose() } catch { }
      }
      if ($sawTimeout -and $samples -ge 3) { break }
      Start-Sleep -Milliseconds 300
    }

    $deltaFinal = Get-DeltaText -Conn $conn -Base $lineBaseT
    $llmTagged = $deltaFinal -match 'LLM 解析：'
    $syncDelta = (Get-SyncCount $conn) - $syncBase
    Write-Host ("      采样 $samples 次，最慢往返 ${worst}ms；本轮出现超时专属句：$(if ($sawTimeout) { '是' } else { '否' })；同步通道 ${syncDelta} 次")
    if ($deltaFinal -match 'LLM 在限时内没有返回') {
      $hitLine = ($deltaFinal -split "`n" | Where-Object { $_ -match 'LLM 在限时内没有返回' } | Select-Object -First 1)
      Write-Host "      本轮新增：$($hitLine.Trim())"
    }
    # 收尾：把 URL 还原，别让这个诊断值留在页面上影响下一个人。
    [void](Invoke-CdpEval $conn "(() => { history.replaceState({}, '', '/'); return location.search; })()" -TimeoutSec 15)

    # 判据顺序是有讲究的（负向实测踩到的）：**先看主线程有没有被占住，再看文案**。
    # 第一次写反了：负向版（超时后仍进同步通道）明明量到 4846ms，却因为
    # 「没抓到超时专属句」先落进「验不到」的缺席分支，报 rc=3——把一次真实的
    # 冻结说成了「本轮没测到」。主线程被占住是硬读数，不需要文案来背书。
    if ($worst -ge 3000) {
      Write-Host "结论：超时之后主线程被占住了 ${worst}ms——同步通道还在参与"
      exit 1
    }
    if (-not $sawTimeout) {
      Write-Host '结论：500ms 内没有出现超时专属句（模型真比 500ms 还快）——本轮验不到，如实报缺席'
      exit 3
    }
    if ($llmTagged) {
      Write-Host '结论：本轮既有超时又有「LLM 解析：」——超时后仍在走同步通道'
      exit 1
    }
    # T066：就算主线程没被测到卡（500ms 的超时太短、模型可能刚好在别处忙），
    # 只要引擎真的调了 self.llm，这里就会记上一笔。读数比文案可靠。
    if ($syncDelta -gt 0) {
      Write-Host "结论：超时之后引擎仍调了同步通道 ${syncDelta} 次（主线程这次没被测到卡，不代表没进去）"
      exit 1
    }
    Write-Host '结论：超时之后没有进同步通道（主线程全程毫秒级响应），本条按规则解析'
    Write-Host "TIMEOUT_PROBE: ok worst=${worst}ms samples=${samples} sync=${syncDelta}"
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
    elseif ($lastDelta -match 'LLM 在限时内没有返回') {
      # T065：超时之后不再进同步通道。判据必须认这句专属文案——
      # 「不是降级」只是文案里的修饰，拿它当判据等于把否定句算成命中（T062 的坑）。
      Write-Host '      LLM 未参与本轮：预取超时，本条按规则解析（未再进同步通道）'
    }
    elseif ($lastDelta -match '本条任务按规则解析') {
      Write-Host '      LLM 未参与：请求失败后按规则解析（原因见上面告警）'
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
