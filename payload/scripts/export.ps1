#Requires -Version 5.1
<#
.SYNOPSIS
    一键导出: 把 output\ 反编译源码打包到 export\ (zip + 目录复制)
.说明
    1. 复制 output 到 export\sources\<jar名>\
    2. 打包为 export\sources.zip
#>

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$Base    = if ($env:DECOMPILE_BASE) { $env:DECOMPILE_BASE } else { Split-Path -Parent $PSScriptRoot }
$OutRoot = Join-Path $Base 'output'
$Export  = Join-Path $Base 'export'

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Log { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] $msg" -ForegroundColor Cyan }
function Write-Ok  { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] OK   $msg" -ForegroundColor Green }
function Write-Err { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] ERROR $msg" -ForegroundColor Red }

if (-not (Test-Path -LiteralPath $OutRoot)) {
    Write-Err "output 目录不存在: $OutRoot  请先运行 一键反编译.bat"
    exit 1
}

$dirs = Get-ChildItem -LiteralPath $OutRoot -Directory -ErrorAction SilentlyContinue
if (-not $dirs) {
    Write-Err "output 目录为空, 没有可导出的源码"
    exit 1
}

Write-Host ""
Write-Host "================ 一键导出 ================" -ForegroundColor Cyan

# 1. 复制到 export\sources
$srcCopy = Join-Path $Export 'sources'
if (Test-Path -LiteralPath $srcCopy) { Remove-Item -LiteralPath $srcCopy -Recurse -Force }
New-Item -ItemType Directory -Path $srcCopy -Force | Out-Null

foreach ($d in $dirs) {
    Copy-Item -LiteralPath $d.FullName -Destination (Join-Path $srcCopy $d.Name) -Recurse -Force
}
Write-Log "已复制 $($dirs.Count) 个源码目录 -> $srcCopy"

# 2. 打包 zip
$zipPath = Join-Path $Export 'sources.zip'
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($srcCopy, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $true)
Write-Ok "已打包: $zipPath"

# 3. 汇总信息
$totalJava = @(Get-ChildItem -LiteralPath $srcCopy -Filter *.java -File -Recurse -ErrorAction SilentlyContinue).Count
$zipSize = [math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 2)

Write-Host "================ 导出完成 ================" -ForegroundColor Cyan
Write-Host "  源码目录 : $srcCopy" -ForegroundColor Green
Write-Host "  zip 包   : $zipPath  ($zipSize MB)" -ForegroundColor Green
Write-Host "  java 文件: $totalJava 个" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
exit 0
