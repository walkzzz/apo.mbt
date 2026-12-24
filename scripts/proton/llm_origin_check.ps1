# 桌面壳能否真正用上 LLM：只取决于一件事——Ollama 的起源白名单放不放行本页起源。
#
# 为什么值得单独一个脚本（T061）：
# T060 的结论是「桌面壳里每一次 LLM 请求都在预检层 403」，而当时的边界面写着一句
# 「放行起源是 Ollama 侧的环境配置，应用侧改不了」。那句是**断言**，没验过。
# 这个脚本把「墙在哪、墙只有一处、拆了就好」变成可复现的检查：
#   - 常态：用真实预检请求问当前端点「放不放行 https://proton.localhost」，三态如实报。
#   - -Verify：不动用户的 Ollama，自己起一个临时实例（另一个端口 + 放行该起源），
#     再问一次。它证明的是「唯一的墙就是白名单」——不是猜测，是同一台机器上的对照。
#
# 三态与退出码：
#   allowed      0   放行了，桌面壳能走 LLM
#   blocked      3   预检 403 且没有任何 Access-Control-* 头（起源白名单未放行）
#   unreachable  4   端点连不上（服务没起 / 端口不对），这是另一件事，别混为一谈
#   fix-*        5   -Fix / -Verify 的前提不成立（找不到 ollama、端口起不来）
#
# 用法：
#   pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1
#   pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Verify
#   pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Fix      # 一条命令修好（会重启 Ollama）
#   pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Port 11435 -Origin https://proton.localhost

param(
  [int]$Port = 11434,
  # T092/D137：默认值从「一个起源」改成「本机所有会用本地 Ollama 的页面来源」。
  # 起因是这轮把 -Fix 当成唯一修法跑了一次，桌面壳立刻好了；但同时还存在第二个使用者——
  # UI 门禁的静态服务 http://127.0.0.1:8790（`ui_story_check.ps1 -Bootstrap` 起的页面，
  # US-7 那条断言就是从它这里调 LLM 的）。-Fix 是**覆盖**语义，写成单个起源就等于
  # 「修好一个、掐掉另一个」，而这两个使用者谁也不该为对方让路。
  # 一个来源的写法照样能用（-Origin https://proton.localhost），逗号分隔也认。
  [string]$Origin = 'https://proton.localhost,http://127.0.0.1:8790,http://localhost:8790',
  [int]$VerifyPort = 11435,
  [switch]$Verify,
  [switch]$Fix
)

$ErrorActionPreference = 'Stop'
$probePath = "/v1/chat/completions"
$origins = @($Origin -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })

function Test-Origin {
  param([int]$P, [string]$O)
  $url = "http://localhost:$P$probePath"
  try {
    $r = Invoke-WebRequest -Uri $url -Method Options -TimeoutSec 20 -SkipHttpErrorCheck -Headers @{
      'Origin'                        = $O
      'Access-Control-Request-Method' = 'POST'
      'Access-Control-Request-Headers' = 'content-type'
    }
    $acao = $r.Headers['Access-Control-Allow-Origin']
    if ($acao) { return @{ state = 'allowed'; detail = "OPTIONS $($r.StatusCode)，ACAO=$acao" } }
    return @{ state = 'blocked'; detail = "OPTIONS $($r.StatusCode)，无 Access-Control-Allow-Origin" }
  } catch {
    return @{ state = 'unreachable'; detail = $_.Exception.Message }
  }
}

Write-Host "▶ 桌面壳 LLM 起源白名单检查"
Write-Host "  端点：http://localhost:$Port$probePath"
Write-Host "  本页起源：$($origins -join ' / ')"

# 每个来源各问一次，取「最坏的那个」作为结论：只要有一个没放行，就不能说「放行了」。
# （三态与退出码的语义不变：allowed 0 / blocked 3 / unreachable 4。）
$results = foreach ($o in $origins) {
  $r = Test-Origin -P $Port -O $o
  Write-Host "  $o → $($r.state)（$($r.detail)）"
  [pscustomobject]@{ origin = $o; state = $r.state; detail = $r.detail }
}
$main = if ($results | Where-Object state -eq 'unreachable') { $results | Where-Object state -eq 'unreachable' | Select-Object -First 1 }
        elseif ($results | Where-Object state -eq 'blocked') { $results | Where-Object state -eq 'blocked' | Select-Object -First 1 }
        else { $results | Select-Object -First 1 }
Write-Host "  当前端点：$($main.state)（$($main.detail)）"

if ($main.state -eq 'blocked') {
  Write-Host ''
  Write-Host '  原因：Ollama 只放行 OLLAMA_ORIGINS 里的起源，默认不含桌面壳的页面起源。'
  Write-Host '  这不是应用缺陷，是环境未放行。两条修法：'
  Write-Host '    ① 一条命令搞定（推荐）：pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Fix'
  Write-Host "    ② 手动：setx OLLAMA_ORIGINS `"$Origin`" 然后重启 Ollama"
  Write-Host '  注意（T061 实测）：setx 写的用户级变量对**已登录会话**不生效——explorer 的环境是登录时'
  Write-Host '  的快照，从托盘新拉起的 Ollama 照样读不到。所以「setx 完再点托盘」会一直是 blocked，'
  Write-Host '  要么重新登录，要么用 -Fix 直接在启动时把变量交给进程。'
}

if ($Fix) {
  Write-Host ''
  Write-Host "▶ 修复：以显式环境重启 Ollama（OLLAMA_ORIGINS=$Origin）"
  $exe = (Get-Command ollama -ErrorAction SilentlyContinue).Source
  if (-not $exe) {
    Write-Host '  ✗ 找不到 ollama 命令，无法重启'
    Write-Host 'ORIGIN_CHECK: cond=fix-unavailable'
    exit 5
  }
  # 托盘与 serve 都停：只停一个的话端口还被老进程占着，新进程起不来，白折腾。
  foreach ($n in @('ollama app', 'ollama')) {
    Get-Process -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
      try { Stop-Process -Id $_.Id -Force -ErrorAction Stop; Write-Host "  - 已停 $($n)（pid=$($_.Id)）" } catch { Write-Host "  ! 停 $($n) 失败：$($_.Exception.Message)" }
    }
  }
  Start-Sleep 3
  # 起服务的姿势有讲究（T061 连踩三次）：
  # 直接 Start-Process 起的 serve 会继承调用方的 stdout/stderr 句柄，而 serve 永不退出，
  # 于是「调用方」要等到服务停止才拿到 EOF——表现是 -Fix 结论都打完了、终端却不返回，
  # 看着像修复卡死，其实早成功了。cmd 的 start /b 也一样（它仍挂同一个控制台）。
  # 走 WMI 创建进程才是真正脱离：没有父控制台可继承，pwsh 立刻返回。
  $cli = 'cmd.exe /c set "OLLAMA_ORIGINS=' + $Origin + '" && "' + $exe + '" serve'
  try {
    $null = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cli } -ErrorAction Stop
  } catch {
    Write-Host "  ! WMI 启动失败（$($_.Exception.Message)），退回 Start-Process"
    $null = Start-Process -FilePath $exe -ArgumentList 'serve' -WindowStyle Hidden -Environment @{ OLLAMA_ORIGINS = $Origin }
  }
  $ready = $false
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) { $ready = $true; break }
  }
  if (-not $ready) {
    Write-Host "  ✗ 重启后 $Port 30s 内没起来"
    Write-Host 'ORIGIN_CHECK: cond=fix-unavailable'
    exit 5
  }
  Write-Host "  ✓ 已就绪（端口 $Port），复检："
  $after = foreach ($o in $origins) {
    $r = Test-Origin -P $Port -O $o
    Write-Host "  $o → $($r.state)（$($r.detail)）"
    [pscustomobject]@{ origin = $o; state = $r.state }
  }
  $main = if ($after | Where-Object state -ne 'allowed') { $after | Where-Object state -ne 'allowed' | Select-Object -First 1 } else { $after | Select-Object -First 1 }
  if ($main.state -eq 'allowed') {
    Write-Host "  ✓ 修复生效（$($origins.Count) 个来源全放行）：现在可以跑 pwsh -NoProfile -File scripts/proton/check_desktop_runtime.sh --deep 看 LLM 真参与"
  }
}

if ($Verify) {
  Write-Host ''
  Write-Host "▶ 对照取证：临时起一个实例（127.0.0.1:$VerifyPort，放行 $Origin），不动用户的 $Port"
  $listen = Get-NetTCPConnection -LocalPort $VerifyPort -State Listen -ErrorAction SilentlyContinue
  $tempPid = $null
  if ($listen) {
    Write-Host "  - 端口 $VerifyPort 已有实例，复用它（不启动、不收场）"
  } else {
    $exe = (Get-Command ollama -ErrorAction SilentlyContinue).Source
    if (-not $exe) {
      Write-Host '  ✗ 找不到 ollama 命令，无法做对照'
      Write-Host 'ORIGIN_CHECK: cond=verify-unavailable'
      exit 5
    }
    $p = Start-Process -FilePath $exe -ArgumentList 'serve' -PassThru -WindowStyle Hidden -Environment @{
      OLLAMA_HOST    = "127.0.0.1:$VerifyPort"
      OLLAMA_ORIGINS = $Origin
    }
    $tempPid = $p.Id
    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
      Start-Sleep -Milliseconds 500
      if (Get-NetTCPConnection -LocalPort $VerifyPort -State Listen -ErrorAction SilentlyContinue) { $ready = $true; break }
    }
    if (-not $ready) {
      Write-Host "  ✗ 临时实例 ${VerifyPort} 30s 内没起来"
      try { taskkill /PID $tempPid /T /F 2>&1 | Out-Null } catch { }
      Write-Host 'ORIGIN_CHECK: cond=verify-unavailable'
      exit 5
    }
    Write-Host "  ✓ 临时实例已就绪（pid=$tempPid）"
  }

  try {
    $mirror = foreach ($o in $origins) {
      $r = Test-Origin -P $VerifyPort -O $o
      Write-Host "  $o → $($r.state)（$($r.detail)）"
      [pscustomobject]@{ origin = $o; state = $r.state }
    }
    $mirrorOk = -not ($mirror | Where-Object state -ne 'allowed')
    if ($mirrorOk -and $main.state -eq 'blocked') {
      Write-Host '  ✓ 对照成立：同一台机器、同一个起源、同一个请求，只差 OLLAMA_ORIGINS——'
      Write-Host '    所以桌面壳连不上 LLM 的唯一原因就是起源白名单，不是 LNA、不是混合内容、不是同步 XHR。'
    } elseif ($mirrorOk -and $main.state -eq 'allowed') {
      Write-Host '  ✓ 两处都放行（当前端点本来就通，对照无差异）'
    } else {
      Write-Host "  ✗ 对照未成立：放行后仍有来源不是 allowed"
    }
  } finally {
    if ($tempPid) {
      try { taskkill /PID $tempPid /T /F 2>&1 | Out-Null } catch { }
      Write-Host "  [收场] 已停临时实例 $tempPid"
    }
  }
}

Write-Host "ORIGIN_CHECK: cond=$($main.state)"
switch ($main.state) {
  'allowed' { exit 0 }
  'blocked' { exit 3 }
  default { exit 4 }
}
