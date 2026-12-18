param(
    [string]$GodotBin = "",
    [string]$ProjectDir = "",
    [string]$OutDir = "",
    [switch]$SkipVerify
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ProjectDir) { $ProjectDir = Join-Path $RepoRoot "godot_project" }
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot "web\dist" }

function Resolve-GodotBin {
    param([string]$Hint)
    if ($Hint -and (Test-Path $Hint)) { return $Hint }
    foreach ($cmd in @("godot", "godot4")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    foreach ($p in @(
        "D:\外国语学院2024级翻译班林港\Godot_v4.8-stable_win64_console.exe",
        "D:\外国语学院2024级翻译班林港\Godot_v4.7.1-stable_win64_console.exe"
    )) {
        if (Test-Path $p) { return $p }
    }
    throw "Godot executable not found."
}

$Godot = Resolve-GodotBin -Hint $GodotBin
if (Test-Path "E:\project\_godot_templates\Godot") {
    $env:APPDATA = "E:\project\_godot_templates"
}

if (-not $SkipVerify) {
    & (Join-Path $PSScriptRoot "verify.ps1") -GodotBin $Godot -ProjectDir $ProjectDir
}

Write-Host "`n=== Exporting Single-Threaded WebGL 2 Build ===" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$outHtml = Join-Path (Resolve-Path $OutDir) "index.html"

$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$expOut = (& $Godot --headless --path $ProjectDir --export-release "Web" $outHtml 2>&1 | Out-String)
$expCode = $LASTEXITCODE
$ErrorActionPreference = $prevPref
Write-Host $expOut
if ($expCode -ne 0) {
    throw "WebGL 2 export failed (exit=$expCode)."
}

Write-Host "`n=== Validating WebGL 2 Artifacts ===" -ForegroundColor Cyan
$totalBytes = 0
foreach ($fname in @("index.html", "index.wasm", "index.pck", "index.js")) {
    $f = Get-Item -Path (Join-Path $OutDir $fname) -ErrorAction SilentlyContinue
    if (-not $f -or $f.Length -le 0) {
        throw "Missing or empty WebGL 2 export artifact: $fname"
    }
    $mb = [math]::Round($f.Length / 1MB, 2)
    Write-Host "[OK] $($f.Name) ($mb MB)" -ForegroundColor Green
    $totalBytes += $f.Length
}
$totalMb = [math]::Round($totalBytes / 1MB, 2)
Write-Host "Total bundle size: $totalMb MB" -ForegroundColor Cyan
Write-Host "Preview locally with:" -ForegroundColor Yellow
Write-Host "  python -m http.server 8000 --bind 127.0.0.1 --directory `"$OutDir`""
