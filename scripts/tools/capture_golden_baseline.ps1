<#
.SYNOPSIS
    Captures Phase 0 Golden Benchmark Baseline screenshots, shot-flight clips, and perf JSON metrics.
.DESCRIPTION
    Implements the Master Validation Protocol from docs/graphics/ULTRA_PHOTOREAL_FINAL_IMPLEMENTATION_GUIDE.md.
    Captures all available golden benchmark scenes (Flagship Driving Range + built courses under
    Courses/UserCourses/ or AppData user://courses/) with deterministic camera/sun overrides and JSON
    VRAM/draw-call/frame-time telemetry. Any benchmark course not yet downloaded/built is reported cleanly.
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$OutputDir = "captures/baseline_phase0",

    [Parameter()]
    [string]$GraphicsQuality = "Ultra",

    [Parameter()]
    [string]$FsrMode = "Quality",

    [Parameter()]
    [string]$Resolution = "1280x720",

    [Parameter()]
    [switch]$IncludeVideo
)

$ErrorActionPreference = "Stop"

$RepoRoot = if ($PSScriptRoot) { (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) } else { (Get-Location).Path }
$captureScript = Join-Path $RepoRoot "scripts\tools\capture_preview.ps1"
$fullOut = if ([System.IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $RepoRoot $OutputDir }
if (-not (Test-Path $fullOut)) {
    New-Item -ItemType Directory -Path $fullOut -Force | Out-Null
}

function Find-BuiltCourseScene([string[]]$NamePatterns) {
    $roots = @(
        (Join-Path $RepoRoot "Courses\UserCourses"),
        (Join-Path $env:APPDATA "Godot\app_userdata\Heckle Golf Simulator\courses")
    )
    foreach ($r in $roots) {
        if (-not (Test-Path $r)) { continue }
        foreach ($dir in (Get-ChildItem -Path $r -Directory -ErrorAction SilentlyContinue)) {
            $scn = Join-Path $dir.FullName "course.scn"
            $tscn = Join-Path $dir.FullName "course.tscn"
            $sceneFile = if (Test-Path $scn) { $scn } elseif (Test-Path $tscn) { $tscn } else { $null }
            if (-not $sceneFile) { continue }
            foreach ($pat in $NamePatterns) {
                if ($dir.Name -like $pat) {
                    return $sceneFile
                }
            }
        }
    }
    return $null
}

$benchmarks = @(
    @{ Id = "range_flagship"; Label = "Flagship Driving Range"; Scene = "res://Courses/Range/range.tscn"; IsRange = $true },
    @{ Id = "coeur_dalene"; Label = "Coeur d'Alene Resort Golf Course"; Scene = (Find-BuiltCourseScene @("*coeur*")); CachedHint = "Courses/CachedGeometry/the_coeur_d_alene_resort_golf_course.json.gz" },
    @{ Id = "parkland"; Label = "Parkland Benchmark"; Scene = (Find-BuiltCourseScene @("*Mid_Vallee*", "*Hilly_Haven*")) },
    @{ Id = "coastal_links"; Label = "Coastal Links Benchmark"; Scene = (Find-BuiltCourseScene @("*Bandon*")) },
    @{ Id = "desert_canyon"; Label = "Desert / Canyon Benchmark"; Scene = (Find-BuiltCourseScene @("*Devil*", "*DragonFly*")) },
    @{ Id = "water_resort"; Label = "Water-Carry Resort Benchmark"; Scene = (Find-BuiltCourseScene @("*Lake_Breeze*", "*Buffalo_Ridge*")) }
)

$summary = @()

foreach ($bm in $benchmarks) {
    if (-not $bm.Scene) {
        $hint = if ($bm.CachedHint) { " (cached geometry ready: $($bm.CachedHint) — build via Course Selector)" } else { " (not built locally)" }
        Write-Warning "[GoldenBaseline] SKIPPED $($bm.Label)$hint"
        $summary += [PSCustomObject]@{ Benchmark = $bm.Label; Status = "SKIPPED"; Scene = $hint.Trim() }
        continue
    }

    $bmOut = Join-Path $fullOut $bm.Id
    if (-not (Test-Path $bmOut)) { New-Item -ItemType Directory -Path $bmOut -Force | Out-Null }

    $middayPng = Join-Path $bmOut "01_midday.png"
    $middayJson = Join-Path $bmOut "01_midday_perf.json"
    Write-Host "[GoldenBaseline] Capturing $($bm.Label) (Midday, $GraphicsQuality, FSR=$FsrMode)..." -ForegroundColor Cyan
    & powershell -ExecutionPolicy Bypass -File $captureScript `
        -Scene $bm.Scene `
        -Screenshot $middayPng `
        -PerfJson $middayJson `
        -GraphicsQuality $GraphicsQuality `
        -FsrMode $FsrMode `
        -SunHour 13.25 `
        -Resolution $Resolution `
        -DelaySeconds 2.5

    $lowSunPng = Join-Path $bmOut "02_low_sun_7am.png"
    $lowSunJson = Join-Path $bmOut "02_low_sun_7am_perf.json"
    Write-Host "[GoldenBaseline] Capturing $($bm.Label) (Low-Sun 7:00 AM, $GraphicsQuality, FSR=$FsrMode)..." -ForegroundColor Cyan
    & powershell -ExecutionPolicy Bypass -File $captureScript `
        -Scene $bm.Scene `
        -Screenshot $lowSunPng `
        -PerfJson $lowSunJson `
        -GraphicsQuality $GraphicsQuality `
        -FsrMode $FsrMode `
        -SunHour 7.0 `
        -Resolution $Resolution `
        -DelaySeconds 2.5

    if ($IncludeVideo -and $bm.IsRange) {
        $vidMp4 = Join-Path $bmOut "07_shot_flight.mp4"
        $vidGif = Join-Path $bmOut "07_shot_flight.gif"
        Write-Host "[GoldenBaseline] Capturing shot-flight video on $($bm.Label)..." -ForegroundColor Cyan
        & powershell -ExecutionPolicy Bypass -File $captureScript `
            -Scene $bm.Scene `
            -Shot "wedge" `
            -Video $vidMp4 `
            -Gif $vidGif `
            -GraphicsQuality $GraphicsQuality `
            -FsrMode $FsrMode `
            -Resolution $Resolution `
            -DelaySeconds 1.5
    }

    $summary += [PSCustomObject]@{ Benchmark = $bm.Label; Status = "CAPTURED"; Scene = $bm.Scene }
}

$manifestPath = Join-Path $fullOut "baseline_manifest.json"
$summary | ConvertTo-Json -Depth 4 | Set-Content -Path $manifestPath -Encoding UTF8
Write-Host ""
Write-Host "[GoldenBaseline] Complete. Manifest: $manifestPath" -ForegroundColor Green
$summary | Format-Table -AutoSize
