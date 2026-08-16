#Requires -Version 5.1
<#
.SYNOPSIS
    一键清空: 清空 drop / output / export 目录, 准备新一轮反编译
.说明
    只清空反编译工作流目录, 不动其他文件
#>

$ErrorActionPreference = 'SilentlyContinue'

$Base    = if ($env:DECOMPILE_BASE) { $env:DECOMPILE_BASE } else { Split-Path -Parent $PSScriptRoot }
$Drop    = Join-Path $Base 'drop'
$OutRoot = Join-Path $Base 'output'
$Export  = Join-Path $Base 'export'

function Write-Log  { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] $msg" -ForegroundColor Cyan }

Write-Host ""
Write-Host "================ 一键清空 ================" -ForegroundColor Yellow

foreach ($d in @($Drop, $OutRoot, $Export)) {
    if (Test-Path -LiteralPath $d) {
        $n = @(Get-ChildItem -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue).Count
        Remove-Item -LiteralPath $d -Recurse -Force
        Write-Log "已清空: $d ($n 项)"
    } else {
        Write-Log "不存在, 跳过: $d"
    }
}

foreach ($d in @($Drop, $OutRoot, $Export)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}
Write-Log "已重建目录: drop / output / export"

Write-Host "================ 清空完成 ================" -ForegroundColor Yellow
Write-Host "  现在把要反编译的 jar 粘贴到: $Drop" -ForegroundColor Green
Write-Host "  然后运行: 一键反编译.bat" -ForegroundColor Green
Write-Host "=======================================" -ForegroundColor Yellow
exit 0
