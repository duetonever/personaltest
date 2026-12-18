param(
    [string]$GodotBin = "",
    [string]$ProjectDir = "",
    [switch]$SkipTests,
    [switch]$SkipLint
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ProjectDir) { $ProjectDir = Join-Path $RepoRoot "godot_project" }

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
    throw "Godot executable not found. Pass -GodotBin <path> or add godot to PATH."
}

$Godot = Resolve-GodotBin -Hint $GodotBin
$env:APPDATA = if (Test-Path "E:\project\_godot_templates\Godot") { "E:\project\_godot_templates" } else { $env:APPDATA }

Write-Host "Using Godot : $Godot" -ForegroundColor DarkGray
Write-Host "Project Dir : $ProjectDir" -ForegroundColor DarkGray

# Gate 1: gdlint static analysis on project-owned scripts (excluding third-party addons)
if (-not $SkipLint) {
    Write-Host "`n=== [Gate 1/4] GDScript Static Lint (gdlint) ===" -ForegroundColor Cyan
    $gdlint = Join-Path $RepoRoot ".venv\Scripts\gdlint.exe"
    if (-not (Test-Path $gdlint)) {
        throw "gdlint not found at $gdlint. Run pip install gdtoolkit inside .venv."
    }
    $lintDirs = @("core", "scenes", "tests") | ForEach-Object { Join-Path $ProjectDir $_ } | Where-Object { Test-Path $_ }
    if ($lintDirs.Count -gt 0) {
        $gdFiles = @()
        foreach ($d in $lintDirs) {
            $gdFiles += Get-ChildItem -Path $d -Recurse -Filter "*.gd" | Select-Object -ExpandProperty FullName
        }
        if ($gdFiles.Count -gt 0) {
            Push-Location $RepoRoot
            try {
                & $gdlint @gdFiles
                if ($LASTEXITCODE -ne 0) { throw "Gate 1 FAILED: gdlint reported issues." }
            } finally {
                Pop-Location
            }
            Write-Host "Linted $($gdFiles.Count) GDScript files cleanly." -ForegroundColor Green
        }
    }
}

# Gate 2: Headless asset import & class_name registry refresh
Write-Host "`n=== [Gate 2/4] Godot Headless Import ===" -ForegroundColor Cyan
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$importOut = (& $Godot --headless --path $ProjectDir --import 2>&1 | Out-String)
$importCode = $LASTEXITCODE
$ErrorActionPreference = $prevPref
Write-Host $importOut
if ($importCode -ne 0 -or $importOut -match "SCRIPT ERROR:|Parse Error:|Failed loading resource|ERROR:.*res://(core|scenes|tests|shaders)") {
    throw "Gate 2 FAILED: Godot headless import detected errors (exit=$importCode)."
}

# Gate 3: Full project script compilation & autoload check (catches errors --import misses)
Write-Host "`n=== [Gate 3/4] Full Project Script Compile & Load Check ===" -ForegroundColor Cyan
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$checkOut = (& $Godot --headless --path $ProjectDir --script "res://core/dev/validate_project.gd" 2>&1 | Out-String)
$checkCode = $LASTEXITCODE
$ErrorActionPreference = $prevPref
Write-Host $checkOut
if ($checkCode -ne 0 -or $checkOut -match "SCRIPT ERROR:|Parse Error:|Compile Error:|VALIDATION_FAILED") {
    throw "Gate 3 FAILED: Script/Scene validation failed (exit=$checkCode)."
}

# Gate 4: GUT Headless Unit Tests
if (-not $SkipTests) {
    Write-Host "`n=== [Gate 4/4] GUT Headless Unit Tests ===" -ForegroundColor Cyan
    $gutScript = Join-Path $ProjectDir "addons\gut\gut_cmdln.gd"
    if (-not (Test-Path $gutScript)) {
        throw "Gate 4 FAILED: GUT addon missing at $gutScript"
    }
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $testOut = (& $Godot --headless --path $ProjectDir -s "addons/gut/gut_cmdln.gd" -gdir="res://tests" -ginclude_subdirs -gexit 2>&1 | Out-String)
    $testCode = $LASTEXITCODE
    $ErrorActionPreference = $prevPref
    Write-Host $testOut
    if ($testCode -ne 0 -or $testOut -match "Failing asserts:\s*[1-9]|SCRIPT ERROR:|Parse Error:") {
        throw "Gate 4 FAILED: GUT unit tests failed (exit=$testCode)."
    }
}

Write-Host "`n=== ALL VERIFY GATES PASSED ===" -ForegroundColor Green
