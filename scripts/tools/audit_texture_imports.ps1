<#
.SYNOPSIS
    Audits and optionally fixes texture/HDRI .import files under Courses/Environments/.
.DESCRIPTION
    Scans every .import file under Courses/Environments/ (skipping shaders) and verifies:
      - compress/mode=2 (VRAM Compressed: BPTC/BC7 desktop, ASTC/ETC2 mobile)
      - mipmaps/generate=true
      - compress/normal_map=1 on pure normal maps (excluding packed *_nrm_rgh* textures)
      - process/fix_alpha_border=true on textures (especially alpha-tested foliage)
    Pass -Fix to update non-compliant .import files in place, then -Reimport to run
    Godot headless import so .ctex artifacts are regenerated cleanly.
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$TargetDir = "Courses/Environments",

    [Parameter()]
    [switch]$Fix,

    [Parameter()]
    [switch]$Reimport,

    [Parameter()]
    [string]$GodotBin = ""
)

$ErrorActionPreference = "Stop"

$RepoRoot = if ($PSScriptRoot) { (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) } else { (Get-Location).Path }
$fullTarget = if ([System.IO.Path]::IsPathRooted($TargetDir)) { $TargetDir } else { Join-Path $RepoRoot $TargetDir }

if (-not (Test-Path $fullTarget)) {
    Write-Error "[AuditImports] Target directory not found: $fullTarget"
    exit 1
}

$importFiles = Get-ChildItem -Path $fullTarget -Filter "*.import" -Recurse | Sort-Object FullName
$issues = @()
$fixedCount = 0

function Test-IsPureNormalMap([string]$Name) {
    $lower = $Name.ToLowerInvariant()
    if ($lower -match "nrm_rgh|normal_rough|[_/]orm([_\-\.]|$)") {
        return $false
    }
    return ($lower -match "(^|[_\-/])normal([_\-\.]|$)") -or ($lower -match "normal-ogl")
}

function Set-IniParam([string]$Content, [string]$Key, [string]$Value) {
    $escapedKey = [regex]::Escape($Key)
    if ($Content -match "(?m)^$escapedKey=.*$") {
        return [regex]::Replace($Content, "(?m)^$escapedKey=.*$", "$Key=$Value")
    }
    if ($Content.EndsWith("`n")) {
        return "$Content$Key=$Value`n"
    }
    return "$Content`n$Key=$Value`n"
}

foreach ($file in $importFiles) {
    $relPath = $file.FullName.Substring($RepoRoot.Length + 1).Replace("\", "/")
    $content = Get-Content -Path $file.FullName -Raw
    if ($content -notmatch 'importer="texture"') {
        continue
    }

    $isPureNormal = Test-IsPureNormalMap $relPath
    $isPreview = $file.Name.ToLowerInvariant() -match "preview\.(jpg|png)\.import$"
    if ($isPreview) {
        continue
    }

    $compressMode = if ($content -match '(?m)^compress/mode=(\d+)') { [int]$matches[1] } else { -1 }
    $mipmapsGen = if ($content -match '(?m)^mipmaps/generate=(\w+)') { $matches[1].ToLowerInvariant() } else { "" }
    $normalMap = if ($content -match '(?m)^compress/normal_map=(\d+)') { [int]$matches[1] } else { -1 }
    $fixAlpha = if ($content -match '(?m)^process/fix_alpha_border=(\w+)') { $matches[1].ToLowerInvariant() } else { "" }
    $detect3d = if ($content -match '(?m)^detect_3d/compress_to=(\d+)') { [int]$matches[1] } else { -1 }

    $fileProblems = @()
    if ($compressMode -ne 2) { $fileProblems += "compress/mode=$compressMode (expected 2)" }
    if ($mipmapsGen -ne "true") { $fileProblems += "mipmaps/generate=$mipmapsGen (expected true)" }
    if ($isPureNormal -and $normalMap -ne 1) { $fileProblems += "compress/normal_map=$normalMap (expected 1)" }
    if ($fixAlpha -ne "true") { $fileProblems += "process/fix_alpha_border=$fixAlpha (expected true)" }
    if ($detect3d -eq 1 -and $compressMode -ne 2) { $fileProblems += "detect_3d/compress_to=1" }

    if ($fileProblems.Count -gt 0) {
        $issues += [PSCustomObject]@{
            File = $relPath
            Problems = ($fileProblems -join "; ")
        }

        if ($Fix) {
            $updated = $content
            $updated = Set-IniParam $updated "compress/mode" "2"
            $updated = Set-IniParam $updated "mipmaps/generate" "true"
            $updated = Set-IniParam $updated "process/fix_alpha_border" "true"
            $updated = Set-IniParam $updated "detect_3d/compress_to" "0"
            if ($isPureNormal) {
                $updated = Set-IniParam $updated "compress/normal_map" "1"
            }
            if ($updated -ne $content) {
                [System.IO.File]::WriteAllText($file.FullName, $updated, [System.Text.UTF8Encoding]::new($false))
                $fixedCount++
            }
        }
    }
}

if ($Fix) {
    Write-Host "[AuditImports] Updated $fixedCount .import file(s) under $TargetDir." -ForegroundColor Cyan
}

if ($Reimport -and ($fixedCount -gt 0 -or $issues.Count -gt 0)) {
    $buildHelpers = Join-Path $RepoRoot "scripts\build_helpers.ps1"
    if (Test-Path $buildHelpers) { . $buildHelpers }
    $godotExe = $GodotBin
    if (-not $godotExe -and (Get-Command Find-GodotExecutable -ErrorAction SilentlyContinue)) {
        $godotExe = Find-GodotExecutable
    }
    if (-not $godotExe -or -not (Test-Path $godotExe)) {
        Write-Error "[AuditImports] Godot executable not found for -Reimport."
        exit 1
    }
    if (Get-Command Configure-DotNet -ErrorAction SilentlyContinue) {
        Configure-DotNet
    }
    Write-Host "[AuditImports] Running Godot headless reimport..." -ForegroundColor Cyan
    $proc = Start-Process -FilePath $godotExe -ArgumentList @("--headless", "--path", $RepoRoot, "--import") -Wait -PassThru -NoNewWindow
    if ($proc.ExitCode -ne 0) {
        Write-Warning "[AuditImports] Godot --import exited with code $($proc.ExitCode)."
    }
}

if ($Fix -and -not $Reimport) {
    Write-Host "[AuditImports] Re-run with -Reimport (or open in Godot editor) to regenerate .ctex caches." -ForegroundColor Yellow
}

if ($issues.Count -gt 0) {
    if ($Fix) {
        Write-Host "[AuditImports] Fixed $($issues.Count) previously non-compliant texture import(s):" -ForegroundColor Green
        $issues | ForEach-Object { Write-Host "  FIXED: $($_.File) [$($_.Problems)]" -ForegroundColor Gray }
        exit 0
    }
    Write-Host "[AuditImports] Found $($issues.Count) non-compliant texture import(s):" -ForegroundColor Red
    $issues | Format-Table -AutoSize
    exit 1
}

Write-Host "[AuditImports] PASS: 0 non-compliant texture imports under $TargetDir." -ForegroundColor Green
exit 0
