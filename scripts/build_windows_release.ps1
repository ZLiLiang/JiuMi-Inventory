[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$IsccPath = "",
    [string]$VcRedistDir = "",
    [switch]$SkipFlutterBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "release_common.ps1")
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Resolve-IsccExecutable {
    param([string]$ExplicitPath)
    $candidates = @()
    if ($ExplicitPath) { $candidates += $ExplicitPath }
    $candidates += @(
        "D:\Tools\InnoSetup6\ISCC.exe",
        "C:\Program Files (x86)\Inno Setup 7\ISCC.exe",
        "C:\Program Files\Inno Setup 7\ISCC.exe",
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe"
    )
    $cmd = Get-Command "ISCC.exe" -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }

    foreach ($path in $candidates) {
        if ($path -and (Test-Path $path -PathType Leaf)) {
            return (Resolve-Path $path).Path
        }
    }
    throw "Inno Setup compiler (ISCC.exe) not found. Pass -IsccPath or install Inno Setup 6/7."
}

function Resolve-VcRedistDirectory {
    param([string]$ExplicitDir)
    if ($ExplicitDir) {
        if (Test-Path $ExplicitDir -PathType Container) {
            return (Resolve-Path $ExplicitDir).Path
        }
        throw "Specified -VcRedistDir does not exist: $ExplicitDir"
    }

    $searchRoots = @(
        "D:\Microsoft Visual Studio\2022\Community\VC\Redist\MSVC",
        "D:\Microsoft Visual Studio\2022\Professional\VC\Redist\MSVC",
        "D:\Microsoft Visual Studio\2022\Enterprise\VC\Redist\MSVC",
        "D:\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC",
        "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Redist\MSVC",
        "C:\Program Files\Microsoft Visual Studio\2022\Professional\VC\Redist\MSVC",
        "C:\Program Files\Microsoft Visual Studio\2022\Enterprise\VC\Redist\MSVC",
        "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC"
    )

    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if ($vswhere -and (Test-Path $vswhere -PathType Leaf)) {
        $vsInstallPaths = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
        foreach ($vsPath in @($vsInstallPaths)) {
            if ($vsPath) {
                $searchRoots = @((Join-Path $vsPath "VC\Redist\MSVC")) + $searchRoots
            }
        }
    }

    foreach ($root in ($searchRoots | Select-Object -Unique)) {
        if (-not (Test-Path $root -PathType Container)) { continue }
        $crtDirs = Get-ChildItem -Path $root -Directory |
            Sort-Object Name -Descending |
            ForEach-Object {
                $x64Dir = Join-Path $_.FullName "x64"
                if (Test-Path $x64Dir -PathType Container) {
                    Get-ChildItem -Path $x64Dir -Directory -Filter "Microsoft.VC14*.CRT" |
                        Sort-Object Name -Descending |
                        ForEach-Object { $_.FullName }
                }
            } |
            Where-Object { $_ -and (Test-Path $_ -PathType Container) }
        if ($crtDirs) {
            return ($crtDirs | Select-Object -First 1)
        }
    }

    throw "Visual C++ x64 CRT redistributable directory (Microsoft.VC143.CRT) not found. Pass -VcRedistDir."
}

Push-Location $RepoRoot
try {
    $pubspecVer = Get-PubspecVersion -PubspecPath (Join-Path $RepoRoot "pubspec.yaml")
    $semVer = if ($Version) { $Version } else { $pubspecVer.SemVer }
    $iscc = Resolve-IsccExecutable -ExplicitPath $IsccPath
    $vcDir = Resolve-VcRedistDirectory -ExplicitDir $VcRedistDir

    Write-Host "==> Building JiuMi-Inventory Windows Release v$semVer (build $($pubspecVer.Build))"
    Write-Host "    ISCC:      $iscc"
    Write-Host "    VC Redist: $vcDir"

    if (-not $SkipFlutterBuild) {
        $flutterArgs = @("build", "windows", "--release")
        if ($Version) {
            $flutterArgs += "--build-name=$semVer"
        }
        & flutter @flutterArgs
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build windows --release failed with exit code $LASTEXITCODE"
        }
    }

    $flutterReleaseDir = Join-Path $RepoRoot "build\windows\x64\runner\Release"
    if (-not (Test-Path (Join-Path $flutterReleaseDir "jiumi_inventory.exe") -PathType Leaf)) {
        throw "Flutter Windows release output not found at $flutterReleaseDir"
    }

    $requiredVcDlls = @(
        "vcruntime140.dll",
        "vcruntime140_1.dll",
        "msvcp140.dll",
        "msvcp140_1.dll",
        "msvcp140_2.dll",
        "concrt140.dll"
    )
    $optionalVcDlls = @(
        "msvcp140_atomic_wait.dll",
        "msvcp140_codecvt_ids.dll",
        "vcruntime140_threads.dll"
    )

    foreach ($dll in $requiredVcDlls) {
        if (-not (Test-Path (Join-Path $vcDir $dll) -PathType Leaf)) {
            throw "Required VC++ runtime DLL missing from ${vcDir}: $dll"
        }
    }

    $stageRoot = Join-Path $RepoRoot "build\release\windows"
    $installerStage = Join-Path $stageRoot "installer_stage"
    $portableStage = Join-Path $stageRoot "portable_stage"
    $distDir = Join-Path $RepoRoot "dist"

    if (Test-Path $stageRoot) {
        Remove-Item -Path $stageRoot -Recurse -Force
    }
    New-Item -Path $installerStage -ItemType Directory -Force | Out-Null
    New-Item -Path $portableStage -ItemType Directory -Force | Out-Null
    New-Item -Path $distDir -ItemType Directory -Force | Out-Null

    Write-Host "==> Staging installer files..."
    Copy-Item -Path (Join-Path $flutterReleaseDir "*") -Destination $installerStage -Recurse -Force

    foreach ($dll in ($requiredVcDlls + $optionalVcDlls)) {
        $src = Join-Path $vcDir $dll
        if (Test-Path $src -PathType Leaf) {
            Copy-Item -Path $src -Destination $installerStage -Force
        }
    }

    # Ensure installed build never carries portable.flag
    $strayFlag = Join-Path $installerStage "portable.flag"
    if (Test-Path $strayFlag) {
        Remove-Item -Path $strayFlag -Force
    }

    Write-Host "==> Staging portable files (with portable.flag)..."
    Copy-Item -Path (Join-Path $installerStage "*") -Destination $portableStage -Recurse -Force
    $portableFlagContent = @(
        "JiuMi-Inventory Portable Mode Marker (ADR 0003)",
        "Keep this file next to jiumi_inventory.exe to store all data under ./data/."
    ) -join "`r`n"
    Set-Content -Path (Join-Path $portableStage "portable.flag") -Value $portableFlagContent -Encoding UTF8

    $issPath = Join-Path $RepoRoot "packaging\windows\jiumi_inventory.iss"
    Write-Host "==> Compiling Inno Setup installer..."
    & $iscc "/DAppVersion=$semVer" "/DStageDir=$installerStage" "/DOutputDir=$distDir" $issPath
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC.exe failed with exit code $LASTEXITCODE"
    }

    $setupExePath = Join-Path $distDir "JiuMi-Inventory-v$semVer-windows-x64-setup.exe"
    if (-not (Test-Path $setupExePath -PathType Leaf)) {
        throw "Expected installer not found: $setupExePath"
    }

    $portableZipPath = Join-Path $distDir "JiuMi-Inventory-v$semVer-windows-x64-portable.zip"
    if (Test-Path $portableZipPath) {
        Remove-Item -Path $portableZipPath -Force
    }
    Write-Host "==> Creating Portable ZIP..."
    Compress-Archive -Path (Join-Path $portableStage "*") -DestinationPath $portableZipPath -CompressionLevel Optimal -Force

    # Verify ZIP contents
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($portableZipPath)
    try {
        $entries = @($zip.Entries | ForEach-Object { $_.FullName })
        $expectedEntries = @("jiumi_inventory.exe", "portable.flag") + $requiredVcDlls
        foreach ($entry in $expectedEntries) {
            if ($entries -notcontains $entry) {
                throw "Portable ZIP verification failed: missing root entry '$entry'"
            }
        }
    } finally {
        $zip.Dispose()
    }

    $checksumFile = Join-Path $distDir "SHA256SUMS-windows.txt"
    Write-Sha256Sums -FilePaths @($setupExePath, $portableZipPath) -OutputPath $checksumFile

    Write-Host ""
    Write-Host "==> Windows release artifacts verified:"
    Write-Host "    Setup EXE:    $setupExePath"
    Write-Host "    Portable ZIP: $portableZipPath"
    Write-Host "    Checksums:    $checksumFile"
} finally {
    Pop-Location
}
