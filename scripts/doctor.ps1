param(
    [string]$GodotBin = ""
)

$ErrorActionPreference = "Continue"
$RepoRoot = Split-Path -Parent $PSScriptRoot

function Resolve-GodotBin {
    param([string]$Hint)
    if ($Hint -and (Test-Path $Hint)) { return $Hint }
    foreach ($cmd in @("godot", "godot4")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    $candidates = @(
        "D:\外国语学院2024级翻译班林港\Godot_v4.8-stable_win64_console.exe",
        "D:\外国语学院2024级翻译班林港\Godot_v4.7.1-stable_win64_console.exe",
        "E:\tools\godot\Godot_v4.8-stable_win64_console.exe",
        "E:\tools\godot\Godot_v4.7.1-stable_win64_console.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

Write-Host "=== Pixel Barista + Godot 4.x Environment Doctor ===" -ForegroundColor Cyan
Write-Host "Repo Root : $RepoRoot"

$resolvedGodot = Resolve-GodotBin -Hint $GodotBin
if ($resolvedGodot) {
    $gVer = (& $resolvedGodot --version 2>&1 | Out-String).Trim()
    Write-Host "[OK] Godot Bin      : $resolvedGodot ($gVer)" -ForegroundColor Green
} else {
    Write-Host "[FAIL] Godot Bin    : Not found in PATH or known paths." -ForegroundColor Red
}

# Check Export Templates (check E:\project\_godot_templates first, then %APPDATA%)
$tplRoots = @(
    "E:\project\_godot_templates\Godot\export_templates",
    "$env:APPDATA\Godot\export_templates"
)
$foundTpl = $null
foreach ($tr in $tplRoots) {
    if (Test-Path $tr) {
        $webZips = Get-ChildItem -Path $tr -Recurse -Filter "web_nothreads_release.zip" -ErrorAction SilentlyContinue
        if ($webZips) {
            $foundTpl = $webZips[0].FullName
            break
        }
    }
}
if ($foundTpl) {
    Write-Host "[OK] Web Template   : $foundTpl" -ForegroundColor Green
} else {
    Write-Host "[WARN] Web Template : web_nothreads_release.zip not found." -ForegroundColor Yellow
}

$venvPy = Join-Path $RepoRoot ".venv\Scripts\python.exe"
if (Test-Path $venvPy) {
    $pyVer = (& $venvPy --version 2>&1 | Out-String).Trim()
    Write-Host "[OK] Python .venv   : $pyVer" -ForegroundColor Green
} else {
    Write-Host "[WARN] Python .venv : Not created yet." -ForegroundColor Yellow
}

$gdlint = Join-Path $RepoRoot ".venv\Scripts\gdlint.exe"
if (Test-Path $gdlint) {
    $glVer = (& $gdlint --version 2>&1 | Out-String).Trim()
    Write-Host "[OK] gdlint         : $glVer" -ForegroundColor Green
} else {
    Write-Host "[WARN] gdlint       : Not installed in .venv." -ForegroundColor Yellow
}

foreach ($addon in @("gut", "dialogue_manager", "phantom_camera")) {
    $aPath = Join-Path $RepoRoot "godot_project\addons\$addon"
    if (Test-Path $aPath) {
        Write-Host "[OK] Godot Addon    : $addon" -ForegroundColor Green
    } else {
        Write-Host "[WARN] Godot Addon  : $addon missing" -ForegroundColor Yellow
    }
}
