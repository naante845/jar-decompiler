#Requires -Version 5.1
<#
.SYNOPSIS
    反编译工作流 - 核心引擎
    一键反编译 drop 目录下所有 jar (含 jar 内嵌 jar), 自动跳过纯原生(无 .class) jar

.工作流
    1. 一键清空.bat      -> clean.ps1      清空 drop / output / export
    2. 一键反编译.bat    -> 本脚本         反编译所有 jar 到 output\
    3. 一键导出.bat      -> export.ps1     打包源码到 export\

.输入输出
    drop\              粘贴要反编译的 jar (可递归子目录)
    output\<jar名>\    反编译后的 .java 源码 + _report.txt
    tools\cfr.jar      主反编译器
    tools\vineflower.jar 回退反编译器(fernflower 兼容)
#>

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$Base    = if ($env:DECOMPILE_BASE) { $env:DECOMPILE_BASE } else { Split-Path -Parent $PSScriptRoot }
$Tools   = Join-Path $Base 'tools'
$Drop    = Join-Path $Base 'drop'
$OutRoot = Join-Path $Base 'output'
$Tmp     = Join-Path $env:SystemDrive 'dcw'
$Cfr     = Join-Path $Tools 'cfr.jar'
$Vine    = Join-Path $Tools 'vineflower.jar'

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Log  { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] $msg" -ForegroundColor Cyan }
function Write-Warn { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] WARN $msg" -ForegroundColor Yellow }
function Write-Err  { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] ERROR $msg" -ForegroundColor Red }
function Write-Ok   { param($msg) Write-Host "[$(Get-Date -Format HH:mm:ss)] OK   $msg" -ForegroundColor Green }

function ConvertTo-LongPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    $full = $Path
    try { $full = [IO.Path]::GetFullPath($Path) } catch { }
    if ($full.StartsWith('\\?\')) { return $full }
    if ($full.StartsWith('\\')) { return '\\?\UNC\' + $full.Substring(2) }
    return '\\?\' + $full
}

# ---------- 工具与目录检查 ----------
function Expand-Jar {
    param([string]$JarFile, [string]$DestDir)
    $destLong = ConvertTo-LongPath $DestDir
    if (-not [IO.Directory]::Exists($destLong)) {
        [IO.Directory]::CreateDirectory($destLong) | Out-Null
    }
    $z = [IO.Compression.ZipFile]::OpenRead($JarFile)
    try {
        foreach ($e in $z.Entries) {
            $ename = $e.FullName
            if ($ename.EndsWith('/') -or $ename.EndsWith('\')) { continue }
            $rel = $ename.Replace('/', [IO.Path]::DirectorySeparatorChar).Replace('\', [IO.Path]::DirectorySeparatorChar)
            $target = Join-Path $DestDir $rel
            $dir = [IO.Path]::GetDirectoryName($target)
            $dirLong = ConvertTo-LongPath $dir
            $tgtLong = ConvertTo-LongPath $target
            if (-not [IO.Directory]::Exists($dirLong)) {
                [IO.Directory]::CreateDirectory($dirLong) | Out-Null
            }
            $inStream = $e.Open()
            try {
                $outStream = [IO.File]::Create($tgtLong)
                try { $inStream.CopyTo($outStream) } finally { $outStream.Dispose() }
            } finally { $inStream.Dispose() }
        }
    } finally { $z.Dispose() }
}

function Get-JarClassCount {
    param([string]$JarFile)
    $z = [IO.Compression.ZipFile]::OpenRead($JarFile)
    try {
        return @($z.Entries | Where-Object { $_.FullName -like '*.class' -and -not $_.FullName.EndsWith('/') }).Count
    } finally { $z.Dispose() }
}

function Export-NestedJarsFromZip {
    param([string]$JarFile, [string]$DestDir)
    $exported = @()
    $destLong = ConvertTo-LongPath $DestDir
    if (-not [IO.Directory]::Exists($destLong)) {
        [IO.Directory]::CreateDirectory($destLong) | Out-Null
    }
    $z = [IO.Compression.ZipFile]::OpenRead($JarFile)
    try {
        $i = 0
        foreach ($e in $z.Entries) {
            $n = $e.FullName
            if ($n.EndsWith('/')) { continue }
            $lower = $n.ToLowerInvariant()
            if (-not ($lower.EndsWith('.jar') -or $lower.EndsWith('.jarinjar') -or $lower.EndsWith('.zip'))) { continue }
            $i++
            $safe = ('n{0}_{1}.jar' -f $i, ([IO.Path]::GetFileNameWithoutExtension($n) -replace '[^\w\.-]', '_'))
            if ($safe.Length -gt 60) { $safe = $safe.Substring(0, 56) + '.jar' }
            $out = Join-Path $DestDir $safe
            $outLong = ConvertTo-LongPath $out
            $inStream = $e.Open()
            try {
                $outStream = [IO.File]::Create($outLong)
                try { $inStream.CopyTo($outStream) } finally { $outStream.Dispose() }
            } finally { $inStream.Dispose() }
            $exported += $out
        }
    } finally { $z.Dispose() }
    return $exported
}

if (-not (Test-Path -LiteralPath $Drop)) {
    New-Item -ItemType Directory -Path $Drop -Force | Out-Null
    Write-Log "已创建 drop 目录: $Drop"
}
foreach ($p in @($Cfr, $Vine)) {
    if (-not (Test-Path -LiteralPath $p)) { Write-Err "缺少工具: $p"; exit 1 }
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) { Write-Err "未找到 java, 请安装 JDK 并加入 PATH"; exit 1 }

if (Test-Path -LiteralPath $Tmp) { Remove-Item -LiteralPath $Tmp -Recurse -Force }
New-Item -ItemType Directory -Path $Tmp -Force | Out-Null

# Java on Windows often cannot open paths with non-ASCII chars (工业插件 -> ????).
# Keep tool jars + working copies under %TEMP%\decompile-work (ASCII-only).
$AsciiTools = Join-Path $Tmp 'tools'
$AsciiIn    = Join-Path $Tmp 'in'
$AsciiOut   = Join-Path $Tmp 'out'
New-Item -ItemType Directory -Path $AsciiTools, $AsciiIn, $AsciiOut -Force | Out-Null
Copy-Item -LiteralPath $Cfr -Destination (Join-Path $AsciiTools 'cfr.jar') -Force
Copy-Item -LiteralPath $Vine -Destination (Join-Path $AsciiTools 'vineflower.jar') -Force
$CfrAscii  = Join-Path $AsciiTools 'cfr.jar'
$VineAscii = Join-Path $AsciiTools 'vineflower.jar'

function Test-AsciiPath {
    param([string]$Path)
    return ($Path -notmatch '[^\x00-\x7F]')
}

function Copy-ToAsciiTemp {
    param([string]$SourcePath, [string]$DestDir, [string]$FileName)
    if (-not (Test-Path -LiteralPath $DestDir)) {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
    }
    $dest = Join-Path $DestDir $FileName
    Copy-Item -LiteralPath $SourcePath -Destination $dest -Force
    return $dest
}

# ---------- 收集所有 jar ----------
$jars = Get-ChildItem -LiteralPath $Drop -Filter *.jar -File -Recurse -ErrorAction SilentlyContinue
if (-not $jars) { Write-Warn "drop 目录下没有任何 jar 文件: $Drop"; exit 0 }
if (-not (Test-Path -LiteralPath $OutRoot)) { New-Item -ItemType Directory -Path $OutRoot -Force | Out-Null }
Write-Log "共发现 $($jars.Count) 个 jar"
if (-not (Test-AsciiPath $Base)) {
    Write-Warn "工作目录含非 ASCII 字符, 已将 Java/工具临时复制到: $Tmp"
}

$stats = [ordered]@{ Total = $jars.Count; Ok = 0; Skip = 0; Fail = 0; Native = 0; TotalJava = 0; TotalClasses = 0 }

# ---------- 用指定反编译器反编译 jar 到目录 ----------
function Invoke-DecompileWith {
    param(
        [string]$JarFile,
        [string]$OutDir,
        [string]$ExtraCp
    )
    $javaCount = 0
    $workId = [Guid]::NewGuid().ToString('N')
    $jarForJava = $JarFile
    $outForJava = $OutDir
    $cpForJava  = $ExtraCp

    try {
        if (-not (Test-AsciiPath $JarFile)) {
            $jarForJava = Copy-ToAsciiTemp -SourcePath $JarFile -DestDir $AsciiIn -FileName "$workId.jar"
        }
        if (-not (Test-AsciiPath $OutDir)) {
            $outForJava = Join-Path $AsciiOut $workId
            New-Item -ItemType Directory -Path $outForJava -Force | Out-Null
        }
        if ($ExtraCp -and -not (Test-AsciiPath $ExtraCp)) {
            $cpForJava = $AsciiIn
        }

        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & java -jar $CfrAscii $jarForJava '--outputdir' $outForJava '--silent' 'true' '--extraclasspath' $cpForJava 1>$null 2>$null
        } finally {
            $ErrorActionPreference = $prevEap
        }
        if ($outForJava -ne $OutDir) {
            if (Test-Path -LiteralPath $OutDir) { Remove-Item -LiteralPath $OutDir -Recurse -Force }
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
            Copy-Item -Path (Join-Path $outForJava '*') -Destination $OutDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        $javaCount = @(Get-ChildItem -LiteralPath $OutDir -Filter *.java -File -Recurse -ErrorAction SilentlyContinue).Count

        if ($javaCount -eq 0) {
            Remove-Item -LiteralPath $OutDir -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
            if ($outForJava -ne $OutDir -and (Test-Path -LiteralPath $outForJava)) {
                Remove-Item -LiteralPath $outForJava -Recurse -Force -ErrorAction SilentlyContinue
                New-Item -ItemType Directory -Path $outForJava -Force | Out-Null
            } else {
                $outForJava = $OutDir
            }
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                & java -jar $VineAscii $jarForJava $outForJava 1>$null 2>$null
            } finally {
                $ErrorActionPreference = $prevEap
            }
            if ($outForJava -ne $OutDir) {
                Copy-Item -Path (Join-Path $outForJava '*') -Destination $OutDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            $javaCount = @(Get-ChildItem -LiteralPath $OutDir -Filter *.java -File -Recurse -ErrorAction SilentlyContinue).Count
        }
    } catch { }
    finally {
        if ($jarForJava -ne $JarFile -and (Test-Path -LiteralPath $jarForJava)) {
            Remove-Item -LiteralPath $jarForJava -Force -ErrorAction SilentlyContinue
        }
        if ($outForJava -ne $OutDir -and (Test-Path -LiteralPath $outForJava)) {
            Remove-Item -LiteralPath $outForJava -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    return $javaCount
}

# ---------- 反编译单个 jar ----------
function Invoke-DecompileJar {
    param([string]$JarFile)

    $name = [IO.Path]::GetFileName($JarFile)
    $workDir = Join-Path $Tmp ([Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null

    $nestedJars = @()
    $classCount = 0
    $extractOk = $true

    # 1. 解压 jar 到工作区 (检查内嵌 jar / class 数量); 超长路径用 \\?\ 前缀
    try {
        Expand-Jar -JarFile $JarFile -DestDir $workDir
    } catch {
        $extractOk = $false
        Write-Warn "  $name 完整解压失败, 改用 zip 扫描继续: $($_.Exception.Message)"
    }

    if ($extractOk) {
        # 1b. 把 .jarinjar / .zip 内嵌包重命名为 .jar, 让后续逻辑统一识别
        foreach ($ext in @('.jarinjar', '.zip')) {
            foreach ($f in (Get-ChildItem -LiteralPath $workDir -Filter "*$ext" -File -Recurse -ErrorAction SilentlyContinue)) {
                $newName = [IO.Path]::GetFileNameWithoutExtension($f.Name) + '.jar'
                Rename-Item -LiteralPath $f.FullName -NewName $newName -ErrorAction SilentlyContinue
            }
        }

        # 2. 收集内嵌 jar 并递归提取 (jar-in-jar, 最多 4 层)
        $depth = 0
        while ($depth -lt 4) {
            $newFound = $false
            $found = Get-ChildItem -LiteralPath $workDir -Filter *.jar -File -Recurse -ErrorAction SilentlyContinue
            foreach ($nj in $found) {
                $njDir = Join-Path $workDir ('n' + [IO.Path]::GetFileNameWithoutExtension($nj.Name))
                if ($njDir.Length -gt 180) { $njDir = Join-Path $workDir ('n' + $depth + '_' + $nestedJars.Count) }
                if (-not (Test-Path -LiteralPath $njDir)) {
                    try {
                        Expand-Jar -JarFile $nj.FullName -DestDir $njDir
                        $nestedJars += $nj.FullName
                        $newFound = $true
                    } catch { Write-Warn "  $name 内嵌 $($nj.Name) 解压失败" }
                }
            }
            if (-not $newFound) { break }
            $depth++
        }

        $classCount = @(Get-ChildItem -LiteralPath $workDir -Filter *.class -File -Recurse -ErrorAction SilentlyContinue).Count
    } else {
        $classCount = Get-JarClassCount -JarFile $JarFile
        $nestedJars = @(Export-NestedJarsFromZip -JarFile $JarFile -DestDir $workDir)
    }

    # 3. 检查是否有 class (纯原生 jar 无 class, 自动跳过)
    if ($classCount -eq 0) {
        Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        return @{ Name = $name; Ok = $false; Java = 0; Classes = 0; Reason = 'no-class-native' }
    }

    # 4. 反编译: 主 jar + 每个内嵌 jar, 输出到 <name>_src/ 和 <name>_src/nested_<inner>/
    $outDir = Join-Path $OutRoot ($name.Replace('.jar', '') + '_src')
    if (Test-Path -LiteralPath $outDir) {
        Remove-Item -LiteralPath $outDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null

    $javaCount = Invoke-DecompileWith -JarFile $JarFile -OutDir $outDir -ExtraCp $Drop
    $nestedCount = 0
    foreach ($nj in $nestedJars) {
        $innerName = [IO.Path]::GetFileNameWithoutExtension($nj)
        if ($innerName.Length -gt 40) { $innerName = $innerName.Substring(0, 40) }
        $innerOut = Join-Path $outDir ("nested_" + $innerName)
        New-Item -ItemType Directory -Path $innerOut -Force | Out-Null
        $n = Invoke-DecompileWith -JarFile $nj -OutDir $innerOut -ExtraCp $Drop
        if ($n -gt 0) { $nestedCount++ }
        $javaCount += $n
    }

    # 5. 报告
    $report = Join-Path $outDir '_report.txt'
    @"
输入 jar   : $JarFile
jar 名称   : $name
class 数   : $classCount
内嵌 jar 数: $($nestedJars.Count) (成功反编译 $nestedCount 个)
java 文件数: $javaCount
完成时间   : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
"@ | Out-File -LiteralPath $report -Encoding utf8

    Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
    return @{ Name = $name; Ok = ($javaCount -gt 0); Java = $javaCount; Classes = $classCount; Reason = '' }
}

# ---------- 主流程 ----------
Write-Host ""
Write-Host "================ 开始反编译 ================" -ForegroundColor Cyan
$results = @()

foreach ($jar in $jars) {
    Write-Log "处理: $($jar.Name)"
    $r = Invoke-DecompileJar -JarFile $jar.FullName
    $results += $r
    if ($r.Ok) {
        Write-Ok "完成: $($r.Name) ($($r.Java) 个 java / $($r.Classes) 个 class)"
        $stats.Ok++; $stats.TotalJava += $r.Java; $stats.TotalClasses += $r.Classes
    } elseif ($r.Reason -eq 'no-class-native') {
        Write-Warn "跳过(纯原生无class): $($r.Name)"
        $stats.Native++
    } else {
        Write-Err "失败: $($r.Name)"
        $stats.Fail++
    }
}

# 清理临时
if (Test-Path -LiteralPath $Tmp) { Remove-Item -LiteralPath $Tmp -Recurse -Force }

# 汇总
$summary = Join-Path $OutRoot '_summary.txt'
@"
反编译汇总: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
=============================================
总 jar 数      : $($stats.Total)
成功           : $($stats.Ok)
纯原生跳过     : $($stats.Native)
失败           : $($stats.Fail)
合计 java 文件 : $($stats.TotalJava)
合计 class     : $($stats.TotalClasses)
输出目录       : $OutRoot
=============================================
"@ | Out-File -LiteralPath $summary -Encoding utf8

Write-Host ""
Write-Host "================ 汇总 ================" -ForegroundColor Cyan
Write-Host "  总 jar : $($stats.Total)   成功: $($stats.Ok)   纯原生跳过: $($stats.Native)   失败: $($stats.Fail)" -ForegroundColor Cyan
Write-Host "  源码   : $OutRoot   (java $($stats.TotalJava) 个)" -ForegroundColor Cyan
Write-Host "  汇总   : $summary" -ForegroundColor Cyan
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host "  下一步: 运行 一键导出.bat 打包源码" -ForegroundColor Green

if ($stats.Fail -gt 0) { exit 1 } else { exit 0 }
