#requires -Version 7.0
<#
.SYNOPSIS
  以「本地 LLM 可用」的方式启动 APO 编排台桌面端（Proton/CEF 打包产物）。

.DESCRIPTION
  为什么需要这个脚本：Chromium 的 Local Network Access 检查会拦
  「非 loopback 页面（https://proton.localhost）→ loopback 目标（localhost:11434）」
  的请求。带 UI 的浏览器会弹授权框，CEF 桌面壳里没人能点确认，请求就一直悬停；
  引擎侧又是同步 XHR，于是整个界面卡死。

  本脚本用 `--disable-features=LocalNetworkAccessChecks` 关掉这项检查再启动，
  本地 Ollama 的语义路由才能用。直接双击 apo.exe 也能跑，但只会走规则模式
  （shell/js 里的启动探测会把跨源判定为不可达，同步调用快速失败降级，不会卡死）。

.EXAMPLE
  pwsh -File scripts/proton/run_desktop.ps1
  pwsh -File scripts/proton/run_desktop.ps1 -DebugPort 9222
#>
[CmdletBinding()]
param(
  [int]$DebugPort = 0,
  [string]$Exe = 'desktop-dist\apo\apo.exe',
  [switch]$NoLocalLlm
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$exePath = if ([System.IO.Path]::IsPathRooted($Exe)) { $Exe } else { Join-Path $root $Exe }
if (-not (Test-Path -LiteralPath $exePath)) {
  Write-Host "找不到打包产物：$exePath"
  Write-Host '先执行：bash scripts/proton/package.sh --release'
  exit 4
}

$args = @()
if (-not $NoLocalLlm) { $args += '--disable-features=LocalNetworkAccessChecks' }
if ($DebugPort -gt 0) { $args += "--remote-debugging-port=$DebugPort" }

Write-Host "启动：$exePath $($args -join ' ')"
Start-Process -FilePath $exePath -ArgumentList $args
