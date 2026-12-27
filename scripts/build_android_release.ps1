[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$Aapt2Path = "",
    [switch]$AllowDebugSigning,
    [switch]$SkipFlutterBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "release_common.ps1")
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Resolve-Aapt2Executable {
    param([string]$ExplicitPath)
    if ($ExplicitPath) {
        if (Test-Path $ExplicitPath -PathType Leaf) {
            return (Resolve-Path $ExplicitPath).Path
        }
        throw "Specified -Aapt2Path does not exist: $ExplicitPath"
    }

    $isUnix = [bool](
        (Get-Variable -Name IsLinux -ErrorAction SilentlyContinue | Where-Object { $_.Value }) -or
        (Get-Variable -Name IsMacOS -ErrorAction SilentlyContinue | Where-Object { $_.Value })
    )
    $aapt2Name = if ($isUnix) { "aapt2" } else { "aapt2.exe" }

    $sdkRoots = @()
    if ($env:ANDROID_HOME) { $sdkRoots += $env:ANDROID_HOME }
    if ($env:ANDROID_SDK_ROOT) { $sdkRoots += $env:ANDROID_SDK_ROOT }
    if (-not $isUnix) { $sdkRoots += "D:\Tools\Android\Sdk" }

    foreach ($root in ($sdkRoots | Select-Object -Unique)) {
        $btDir = Join-Path $root "build-tools"
        if (-not (Test-Path $btDir -PathType Container)) { continue }
        $aapt2 = Get-ChildItem -Path $btDir -Directory |
            Sort-Object Name -Descending |
            ForEach-Object { Join-Path $_.FullName $aapt2Name } |
            Where-Object { Test-Path $_ -PathType Leaf } |
            Select-Object -First 1
        if ($aapt2) { return $aapt2 }
    }

    $cmd = Get-Command $aapt2Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    throw "$aapt2Name not found in Android SDK build-tools. Pass -Aapt2Path or set ANDROID_HOME."
}

function Test-MergedManifestAudit {
    param(
        [string]$Aapt2,
        [string]$ApkPath
    )

    Write-Host "==> Auditing merged AndroidManifest.xml: $(Split-Path $ApkPath -Leaf)"
    $xmlTree = & $Aapt2 dump xmltree $ApkPath --file AndroidManifest.xml
    if ($LASTEXITCODE -ne 0) {
        throw "aapt2 dump xmltree failed for $ApkPath"
    }
    $text = $xmlTree -join "`n"

    # 1. Verify applicationId / package
    if ($text -notmatch 'A:\s+package="com\.jiumi\.inventory"') {
        throw "Manifest audit FAILED ($ApkPath): expected package=""com.jiumi.inventory"""
    }

    # 2. Verify allowBackup="false" (0x0)
    if ($text -notmatch 'A:\s+http://schemas\.android\.com/apk/res/android:allowBackup\(0x[0-9a-f]+\)=false') {
        throw "Manifest audit FAILED ($ApkPath): android:allowBackup must be false"
    }

    # 3. Verify fullBackupContent="false" (0x0)
    if ($text -notmatch 'A:\s+http://schemas\.android\.com/apk/res/android:fullBackupContent\(0x[0-9a-f]+\)=false') {
        throw "Manifest audit FAILED ($ApkPath): android:fullBackupContent must be false"
    }

    # 4. Verify dataExtractionRules is bound and its packaged XML excludes cloud-backup & device-transfer
    if ($text -notmatch 'A:\s+http://schemas\.android\.com/apk/res/android:dataExtractionRules\(0x[0-9a-f]+\)=@(0x[0-9a-f]+)') {
        throw "Manifest audit FAILED ($ApkPath): android:dataExtractionRules must reference @xml/data_extraction_rules"
    }
    $rulesResId = $Matches[1]
    $resDump = & $Aapt2 dump resources $ApkPath
    if ($LASTEXITCODE -ne 0) {
        throw "aapt2 dump resources failed for $ApkPath"
    }
    $packagedRulesPath = $null
    for ($i = 0; $i -lt $resDump.Count; $i++) {
        if ($resDump[$i] -match ("resource\s+" + [regex]::Escape($rulesResId) + "\s+xml/")) {
            for ($j = $i + 1; $j -lt [Math]::Min($i + 4, $resDump.Count); $j++) {
                if ($resDump[$j] -match '\(file\)\s+(\S+)\s+type=XML') {
                    $packagedRulesPath = $Matches[1]
                    break
                }
            }
            break
        }
    }
    if (-not $packagedRulesPath) {
        throw "Manifest audit FAILED ($ApkPath): could not resolve packaged XML path for dataExtractionRules resource $rulesResId"
    }
    $rulesTree = & $Aapt2 dump xmltree $ApkPath --file $packagedRulesPath
    if ($LASTEXITCODE -ne 0) {
        throw "Manifest audit FAILED ($ApkPath): failed to read packaged $packagedRulesPath"
    }
    $rulesText = $rulesTree -join "`n"
    foreach ($requiredToken in @('E: cloud-backup', 'E: device-transfer', 'E: exclude', 'domain="database"', 'domain="root"')) {
        if ($rulesText -notmatch [regex]::Escape($requiredToken)) {
            throw "Manifest audit FAILED ($ApkPath): $packagedRulesPath missing required exclusion '$requiredToken'"
        }
    }

    # 5. Verify permissions are strictly limited to LAN sync, optional QR camera, and in-app APK updates
    $allowedPermissions = @(
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.CAMERA",
        "android.permission.REQUEST_INSTALL_PACKAGES",
        "com.jiumi.inventory.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
    )

    $foundPermissions = @()
    $lines = $xmlTree
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*E:\s+uses-permission\b') {
            for ($j = $i + 1; $j -lt $lines.Count; $j++) {
                if ($lines[$j] -match '^\s*E:\s+') { break }
                if ($lines[$j] -match 'android:name\(0x[0-9a-f]+\)="([^"]+)"') {
                    $foundPermissions += $Matches[1]
                    break
                }
            }
        }
    }

    $unexpected = @($foundPermissions | Where-Object { $allowedPermissions -notcontains $_ })
    if ($unexpected.Count -gt 0) {
        throw "Manifest audit FAILED ($ApkPath): unexpected permissions found: $($unexpected -join ', ')"
    }

    $requiredPermissions = @(
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.CAMERA",
        "android.permission.REQUEST_INSTALL_PACKAGES"
    )
    foreach ($req in $requiredPermissions) {
        if ($foundPermissions -notcontains $req) {
            throw "Manifest audit FAILED ($ApkPath): missing required permission $req"
        }
    }

    Write-Host "    [PASS] package=com.jiumi.inventory, allowBackup=false, fullBackupContent=false, dataExtractionRules=verified"
    Write-Host "    [PASS] permissions: $($foundPermissions -join ', ')"
}

Push-Location $RepoRoot
try {
    $pubspecVer = Get-PubspecVersion -PubspecPath (Join-Path $RepoRoot "pubspec.yaml")
    $semVer = if ($Version) { $Version } else { $pubspecVer.SemVer }
    $aapt2 = Resolve-Aapt2Executable -ExplicitPath $Aapt2Path

    $keyPropsPath = [System.IO.Path]::Combine($RepoRoot, "android", "key.properties")
    $hasEnvKeystore = -not [string]::IsNullOrWhiteSpace($env:JIUMI_KEYSTORE_PATH)
    $hasReleaseKeystore = (Test-Path $keyPropsPath -PathType Leaf) -or $hasEnvKeystore

    if (-not $SkipFlutterBuild -and -not $hasReleaseKeystore -and -not $AllowDebugSigning) {
        throw (
            "No Android release signing credentials found (android/key.properties or JIUMI_KEYSTORE_PATH). " +
            "Configure release signing per android/key.properties.example, or pass -AllowDebugSigning for local dry-run only."
        )
    }

    Write-Host "==> Building JiuMi-Inventory Android Release APKs v$semVer (versionCode base $($pubspecVer.Build))"
    Write-Host "    aapt2: $aapt2"
    if ($AllowDebugSigning -and -not $hasReleaseKeystore) {
        Write-Warning "Using debug signing (-AllowDebugSigning). Do NOT distribute these APKs to store devices."
    }

    if (-not $SkipFlutterBuild) {
        $flutterArgs = @("build", "apk", "--release", "--split-per-abi")
        if ($Version) {
            $flutterArgs += "--build-name=$semVer"
        }
        if ($AllowDebugSigning) {
            $flutterArgs += "--android-project-arg=allowDebugSigning=true"
        }
        & flutter @flutterArgs
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build apk --release --split-per-abi failed with exit code $LASTEXITCODE"
        }
    }

    $apkOutDir = [System.IO.Path]::Combine($RepoRoot, "build", "app", "outputs", "flutter-apk")
    $srcArm64 = Join-Path $apkOutDir "app-arm64-v8a-release.apk"
    $srcArmV7 = Join-Path $apkOutDir "app-armeabi-v7a-release.apk"

    foreach ($src in @($srcArm64, $srcArmV7)) {
        if (-not (Test-Path $src -PathType Leaf)) {
            throw "Expected split APK not found: $src"
        }
    }

    $distDir = Join-Path $RepoRoot "dist"
    New-Item -Path $distDir -ItemType Directory -Force | Out-Null

    $dstArm64 = Join-Path $distDir "JiuMi-Inventory-v$semVer-android-arm64-v8a.apk"
    $dstArmV7 = Join-Path $distDir "JiuMi-Inventory-v$semVer-android-armeabi-v7a.apk"

    Copy-Item -Path $srcArm64 -Destination $dstArm64 -Force
    Copy-Item -Path $srcArmV7 -Destination $dstArmV7 -Force

    Test-MergedManifestAudit -Aapt2 $aapt2 -ApkPath $dstArm64
    Test-MergedManifestAudit -Aapt2 $aapt2 -ApkPath $dstArmV7

    $checksumFile = Join-Path $distDir "SHA256SUMS-android.txt"
    Write-Sha256Sums -FilePaths @($dstArm64, $dstArmV7) -OutputPath $checksumFile

    Write-Host ""
    Write-Host "==> Android release artifacts verified:"
    Write-Host "    arm64-v8a (primary):    $dstArm64"
    Write-Host "    armeabi-v7a (fallback): $dstArmV7"
    Write-Host "    Checksums:              $checksumFile"
} finally {
    Pop-Location
}
