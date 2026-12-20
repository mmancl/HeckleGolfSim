<#
.SYNOPSIS
    Builds the release Windows standalone executable (.exe) for Heckle Golf Simulator.
.DESCRIPTION
    Compiles the C# .NET solution, exports the Godot Windows Desktop release preset,
    and packages the executable, PCK, native DLLs, and .NET dependencies into a
    ready-to-distribute ZIP file for Google Drive upload.
.PARAMETER OutputDir
    Directory where the distribution ZIP will be placed (default: dist).
.PARAMETER Zip
    Whether to package the build into a ZIP archive (default: $true).
.PARAMETER Clean
    Clean the staging directory before building.
.PARAMETER CustomGodotPath
    Explicit path to the Godot console executable (optional).
.EXAMPLE
    .\build_windows.ps1
.EXAMPLE
    .\build_windows.ps1 -Clean
#>

[CmdletBinding()]
param(
    [string]$OutputDir = "dist",
    [switch]$Zip = $true,
    [switch]$Clean = $false,
    [string]$CustomGodotPath = ""
)

$ErrorActionPreference = "Stop"

Write-Host "=======================================================" -ForegroundColor Cyan
Write-Host "  Heckle Golf Simulator - Windows Executable Builder   " -ForegroundColor Cyan
Write-Host "=======================================================" -ForegroundColor Cyan
Write-Host ""

# Helper loader
$helperScript = Join-Path (Split-Path -Parent $PSScriptRoot) "build_helpers.ps1"
if (-not (Test-Path $helperScript)) {
    $helperScript = Join-Path $PSScriptRoot "..\build_helpers.ps1"
}
if (Test-Path $helperScript) {
    . (Resolve-Path $helperScript).Path
}

# Resolve Repo Root
if (Get-Command "Get-RepoRoot" -ErrorAction SilentlyContinue) {
    $RepoRoot = Get-RepoRoot
} else {
    $dir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
    while ($dir -and (Test-Path $dir)) {
        if (Test-Path (Join-Path $dir "project.godot")) { $RepoRoot = (Resolve-Path $dir).Path; break }
        $parent = Split-Path -Parent $dir
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    if (-not $RepoRoot) { $RepoRoot = (Get-Location).Path }
}
Set-Location $RepoRoot

# 1. Resolve Version
$Version = "0.92.2"
if (Get-Command "Get-ProjectMetadata" -ErrorAction SilentlyContinue) {
    $meta = Get-ProjectMetadata $RepoRoot
    $Version = $meta.VersionName
} else {
    $ProjectGodot = Join-Path $RepoRoot "project.godot"
    if (Test-Path $ProjectGodot) {
        $content = Get-Content $ProjectGodot -Raw
        if ($content -match 'config/version="([^"]+)"') { $Version = $matches[1] }
    }
}
Write-Host "Game Version:   $Version" -ForegroundColor Green

# 2. Locate .NET SDK
if (Get-Command "Configure-DotNet" -ErrorAction SilentlyContinue) {
    Configure-DotNet
} else {
    $DotNetRoot = $env:DOTNET_ROOT
    if (-not $DotNetRoot -or -not (Test-Path (Join-Path $DotNetRoot "sdk"))) {
        $userDotNet = Join-Path $env:USERPROFILE ".dotnet"
        if (Test-Path (Join-Path $userDotNet "sdk")) { $DotNetRoot = $userDotNet }
    }
    if ($DotNetRoot -and (Test-Path $DotNetRoot)) {
        $env:DOTNET_ROOT = $DotNetRoot
        $env:DOTNET_ROOT_X64 = $DotNetRoot
        $env:DOTNET_MULTILEVEL_LOOKUP = "0"
        $env:PATH = "$DotNetRoot;$env:PATH"
        Write-Host ".NET Root:      $DotNetRoot" -ForegroundColor Gray
    }
    $env:UseSharedCompilation = "false"
    $env:MSBUILDDISABLENODEREUSE = "1"
    $env:DOTNET_CLI_DO_NOT_USE_MSBUILD_SERVER = "1"
}

# Ensure Godot ignores build, dist, and native build folders
if (Get-Command "Ensure-GodotIgnore" -ErrorAction SilentlyContinue) {
    Ensure-GodotIgnore $RepoRoot
} else {
    @("build", "dist", "android\build") | ForEach-Object {
        $targetDir = Join-Path $RepoRoot $_
        if (-not (Test-Path $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
        $gdignorePath = Join-Path $targetDir ".gdignore"
        if (-not (Test-Path $gdignorePath)) { New-Item -ItemType File -Path $gdignorePath -Force | Out-Null }
    }
}

# 3. Locate Godot Console Executable
if (Get-Command "Find-GodotExecutable" -ErrorAction SilentlyContinue) {
    $GodotExe = Find-GodotExecutable $CustomGodotPath
} else {
    $candidates = @(
        $CustomGodotPath,
        $env:GODOT_BIN,
        (Join-Path $env:USERPROFILE "Downloads\Godot_v4.7-stable_mono_win64\Godot_v4.7-stable_mono_win64\Godot_v4.7-stable_mono_win64_console.exe"),
        (Join-Path $env:USERPROFILE "Downloads\Godot_v4.7-stable_mono_win64\Godot_v4.7-stable_mono_win64\Godot_v4.7-stable_mono_win64.exe"),
        (Get-Command "godot" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    )
    $GodotExe = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

if (-not $GodotExe) {
    throw "Godot executable not found! Please install Godot 4.7 Mono, set GODOT_BIN, or pass -CustomGodotPath."
}
Write-Host "Godot Binary:   $GodotExe" -ForegroundColor Gray

# Ensure Godot editor configuration directory & settings exist to suppress teardown warnings/hangs
$godotConfigDir = Join-Path $env:APPDATA "Godot"
if (-not (Test-Path $godotConfigDir)) {
    New-Item -ItemType Directory -Path $godotConfigDir -Force | Out-Null
}
$settingsContent = @"
[godot_resource type="EditorSettings" format=3]

[resource]
export/android/shutdown_adb_on_exit = false
"@
@("editor_settings-4.tres", "editor_settings-4.7.tres") | ForEach-Object {
    $settingsPath = Join-Path $godotConfigDir $_
    if (-not (Test-Path $settingsPath)) {
        Set-Content -Path $settingsPath -Value $settingsContent -Encoding UTF8
    }
}

# 4. Check Export Templates
$TemplatesDir = Join-Path $env:APPDATA "Godot\export_templates\4.7.stable.mono"
$WinTemplate = Join-Path $TemplatesDir "windows_release_x86_64.exe"
if (-not (Test-Path $WinTemplate)) {
    Write-Host "Windows export template not found. Downloading templates..." -ForegroundColor Yellow
    $installScript = Join-Path $RepoRoot "scripts\build\install_export_templates.ps1"
    if (Test-Path $installScript) {
        & powershell -ExecutionPolicy Bypass -File $installScript
    } else {
        throw "Missing export templates and $installScript not found."
    }
}

# 5. Prepare Staging Directory
$StagingRoot = Join-Path $RepoRoot "build\windows\HeckleGolfSim-Windows-v$Version"
if ($Clean -and (Test-Path $StagingRoot)) {
    Write-Host "Cleaning staging directory..." -ForegroundColor Gray
    Remove-Item -Path $StagingRoot -Recurse -Force
}
if (-not (Test-Path $StagingRoot)) {
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
}

# Target executable output
$TargetExe = Join-Path $StagingRoot "HeckleGolfSim.exe"
$TargetPck = Join-Path $StagingRoot "HeckleGolfSim.pck"

Write-Host ""
Write-Host "[1/3] Pre-compiling C# .NET solution for Windows (ExportRelease)..." -ForegroundColor Green
& dotnet build -c ExportRelease -p:GodotTargetPlatform=windows -p:UseSharedCompilation=false -nr:false
if ($LASTEXITCODE -ne 0) {
    throw "dotnet build failed with exit code $LASTEXITCODE"
}

Write-Host "[2/3] Exporting Windows Desktop release via Godot..." -ForegroundColor Green
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $GodotExe
$psi.Arguments = "--headless --path `"$RepoRoot`" --export-release `"Windows Desktop`" `"$TargetExe`""
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true

$proc = [System.Diagnostics.Process]::Start($psi)

$savepackDone = $false
$exportComplete = $false
$doneTimer = $null
$gracePeriodSeconds = 5
$maxTimeoutSeconds = 600   # 10 minutes safety watchdog
$overallTimer = [System.Diagnostics.Stopwatch]::StartNew()
$lastActivityTimer = [System.Diagnostics.Stopwatch]::StartNew()

$outTask = $proc.StandardOutput.ReadLineAsync()
$errTask = $proc.StandardError.ReadLineAsync()

while (-not $proc.HasExited -or $outTask -or $errTask) {
    $hadOutput = $false

    $taskList = [System.Collections.Generic.List[System.Threading.Tasks.Task]]::new()
    if ($outTask) { $taskList.Add($outTask) }
    if ($errTask) { $taskList.Add($errTask) }

    if ($taskList.Count -gt 0) {
        $idx = [System.Threading.Tasks.Task]::WaitAny($taskList.ToArray(), 50)
        if ($idx -ge 0) {
            # Drain all currently available standard output lines immediately
            while ($outTask -and $outTask.IsCompleted) {
                $line = $outTask.Result
                if ($line -ne $null) {
                    $hadOutput = $true
                    Write-Host $line
                    $cleanLine = $line -replace '\x1b\[[0-9;]*[a-zA-Z]', ''
                    if ($cleanLine -cmatch '^\s*\[\s*DONE\s*\]\s*savepack\b') {
                        $savepackDone = $true
                        if (-not $doneTimer) {
                            $doneTimer = [System.Diagnostics.Stopwatch]::StartNew()
                            Write-Host "[WATCHDOG] Export pack finalized ([DONE] savepack). Monitoring engine teardown..." -ForegroundColor Cyan
                        }
                    }
                    $outTask = $proc.StandardOutput.ReadLineAsync()
                } else {
                    $outTask = $null
                    break
                }
            }

            # Drain all currently available standard error lines immediately
            while ($errTask -and $errTask.IsCompleted) {
                $errLine = $errTask.Result
                if ($errLine -ne $null) {
                    $hadOutput = $true
                    Write-Host $errLine -ForegroundColor Yellow
                    $cleanErr = $errLine -replace '\x1b\[[0-9;]*[a-zA-Z]', ''
                    if ($cleanErr -match 'shutdown_adb_on_exit' -and $savepackDone) {
                        Write-Host "[WATCHDOG] Engine shutdown sequence reached (shutdown_adb_on_exit)." -ForegroundColor Cyan
                        if (-not $doneTimer) {
                            $doneTimer = [System.Diagnostics.Stopwatch]::StartNew()
                        }
                    }
                    $errTask = $proc.StandardError.ReadLineAsync()
                } else {
                    $errTask = $null
                    break
                }
            }
        }
    }

    if ($hadOutput) {
        $lastActivityTimer.Restart()
    }

    # Check on-disk completion: both TargetExe and TargetPck exist
    $filesOnDisk = (Test-Path $TargetExe) -and (Test-Path $TargetPck)
    if ($filesOnDisk) {
        $pckItem = Get-Item $TargetPck -ErrorAction SilentlyContinue
        if ($pckItem -and $pckItem.Length -gt 50000000) {
            if (-not $doneTimer -and $savepackDone) {
                $doneTimer = [System.Diagnostics.Stopwatch]::StartNew()
            }
            if (-not $doneTimer -and ($lastActivityTimer.Elapsed.TotalSeconds -ge 30)) {
                Write-Host "[WATCHDOG] Package is complete on disk ($([math]::Round($pckItem.Length / 1MB, 1)) MB) and engine quiet for 30s. Finalizing..." -ForegroundColor Cyan
                $doneTimer = [System.Diagnostics.Stopwatch]::StartNew()
            }
        }
    }

    # If savepack is done (or engine entered exit shutdown), files exist on disk, and grace period elapsed, force exit
    if ($doneTimer -and $filesOnDisk -and ($doneTimer.Elapsed.TotalSeconds -ge $gracePeriodSeconds)) {
        Write-Host "Export package files generated successfully on disk. Engine teardown finalized ($([int]$doneTimer.Elapsed.TotalSeconds)s elapsed). Finalizing Godot process..." -ForegroundColor Gray
        $exportComplete = $true
        break
    }

    # Inactivity watchdog: If files exist on disk, savepack completed, and no output for 15 seconds
    if ($filesOnDisk -and $savepackDone -and ($lastActivityTimer.Elapsed.TotalSeconds -ge 15)) {
        Write-Host "Export files verified on disk and no engine activity for 15s. Finalizing Godot process..." -ForegroundColor Gray
        $exportComplete = $true
        break
    }

    # Safety overall watchdog (10 minutes)
    if ($overallTimer.Elapsed.TotalSeconds -ge $maxTimeoutSeconds) {
        Write-Host "[WATCHDOG] Maximum export timeout ($maxTimeoutSeconds s) reached!" -ForegroundColor Red
        break
    }

    if ($proc.HasExited -and -not $outTask -and -not $errTask) {
        $exportComplete = $true
        break
    }
}

# Cleanly terminate Godot and all child processes to release locks
try {
    if (-not $proc.HasExited) {
        try { $proc.Kill($true) } catch { $proc.Kill() }
    }
} catch { }

try {
    if ($proc.Id) {
        & taskkill.exe /PID $proc.Id /T /F 2>$null | Out-Null
    }
} catch { }

Get-Process -Name Godot*, VBCSCompiler -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $TargetExe) -or -not (Test-Path $TargetPck)) {
    throw "Godot export failed (exit code $($proc.ExitCode)). Target executable or package not found at $TargetExe / $TargetPck"
}

# Ensure .NET data folder is present and accessible
$heckleData = Join-Path $StagingRoot "data_HeckleGolfSim_windows_x86_64"

# Stage Python mediapipe & camera server for webcam streaming & pose detection
$serverSrc = Join-Path $RepoRoot "UI\GolferCamera\mediapipe_server"
$serverDst = Join-Path $StagingRoot "UI\GolferCamera\mediapipe_server"
if (Test-Path $serverSrc) {
    Write-Host "Staging MediaPipe & camera server..." -ForegroundColor Gray
    New-Item -ItemType Directory -Path $serverDst -Force | Out-Null
    Get-ChildItem -Path $serverSrc -Exclude "node_modules", ".git*", "__pycache__" | Copy-Item -Destination $serverDst -Recurse -Force
}

# Stage square_camera_feed bridge binary for Ball Impact Camera (Windows: Square Omni + Home Edition)
$sqDst = Join-Path $StagingRoot "addons\square_camera_feed\bin\windows"
$sqSrc = Join-Path $RepoRoot "addons\square_camera_feed\bin\windows\square_camera_feed.exe"
$sqBuilder = Join-Path $RepoRoot "addons\square_camera_feed\build_square_camera_feed.py"
if (-not (Test-Path $sqSrc) -and (Test-Path $sqBuilder)) {
    Write-Host "Building bundled square_camera_feed.exe (Omni + Home Edition) from source..." -ForegroundColor Gray
    try {
        & python $sqBuilder --install-deps
        if ($LASTEXITCODE -ne 0) { throw "build_square_camera_feed.py exited with $LASTEXITCODE" }
    } catch {
        Write-Host "[WARNING] Could not build square_camera_feed.exe from source: $_" -ForegroundColor Yellow
    }
}
if (Test-Path $sqSrc) {
    Write-Host "Staging local square_camera_feed.exe (Omni + Home Edition)..." -ForegroundColor Gray
    New-Item -ItemType Directory -Path $sqDst -Force | Out-Null
    Get-ChildItem -Path (Split-Path $sqSrc -Parent) -Exclude "shots" | Copy-Item -Destination $sqDst -Recurse -Force
} else {
    Write-Host "[WARNING] square_camera_feed.exe not found at $sqSrc; skipping Ball Impact bridge bundling." -ForegroundColor Yellow
}

# Clean any leftover temporary export files
Get-ChildItem -Path $StagingRoot -Filter "*.tmp" -ErrorAction SilentlyContinue | Remove-Item -Force

Write-Host "[OK] Executable and assets exported successfully to: $StagingRoot" -ForegroundColor Green

# 6. Create README / Quick Start inside the distribution folder
$readmeContent = @"
Heckle Golf Simulator (v$Version) - Windows
=============================================

How to Run:
1. Double-click HeckleGolfSim.exe.
2. If Windows Defender SmartScreen displays a warning ("Windows protected your PC"):
   - Click "More info"
   - Click "Run anyway"
   (This is normal for newly exported indie executables without a purchased EV code-signing certificate).

Requirements:
- Windows 10 / 11 (64-bit)
- DirectX 12 / Vulkan compatible GPU
"@
Set-Content -Path (Join-Path $StagingRoot "HOW_TO_RUN.txt") -Value $readmeContent -Encoding UTF8

# 7. Package ZIP if requested
if ($Zip) {
    $DistDir = Join-Path $RepoRoot $OutputDir
    if (-not (Test-Path $DistDir)) {
        New-Item -ItemType Directory -Path $DistDir -Force | Out-Null
    }
    $ZipPath = Join-Path $DistDir "HeckleGolfSim-Windows-v$Version.zip"
    if (Test-Path $ZipPath) {
        Remove-Item $ZipPath -Force
    }
    
    Write-Host ""
    Write-Host "[3/3] Packaging into ZIP archive..." -ForegroundColor Green
    # Push into staging dir so tar captures files without leading folder/dot prefixes
    Push-Location $StagingRoot
    try {
        if (Get-Command "tar.exe" -ErrorAction SilentlyContinue) {
            & tar.exe -a -c -f $ZipPath *
        } else {
            Add-Type -AssemblyName 'System.IO.Compression.FileSystem'
            [System.IO.Compression.ZipFile]::CreateFromDirectory($StagingRoot, $ZipPath, [System.IO.Compression.CompressionLevel]::Fastest, $false)
        }
    } finally {
        Pop-Location
    }
    
    $fileItem = Get-Item $ZipPath
    $sizeMB = [math]::Round($fileItem.Length / 1MB, 2)
    if ($fileItem.Length -lt 250000000) {
        throw "Windows export zip is incomplete or corrupted! Size is only $sizeMB MB (expected ~450-550 MB). Failing build to prevent publishing bad release."
    }
    
    Write-Host ""
    Write-Host "=======================================================" -ForegroundColor Green
    Write-Host " [SUCCESS] Windows Build Complete & Packaged!          " -ForegroundColor Green
    Write-Host " Output File: $ZipPath" -ForegroundColor White
    Write-Host " Archive Size: $sizeMB MB" -ForegroundColor White
    Write-Host "=======================================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Upload to Google Drive:" -ForegroundColor Cyan
    Write-Host "1. Upload '$ZipPath' to your Google Drive." -ForegroundColor White
    Write-Host "2. Set sharing to 'Anyone with the link can view/download'." -ForegroundColor White
    Write-Host "3. Share the link in your Discord channel with the installation instructions!" -ForegroundColor White
} else {
    Write-Host ""
    Write-Host "[SUCCESS] Windows build available at: $StagingRoot" -ForegroundColor Green
}
