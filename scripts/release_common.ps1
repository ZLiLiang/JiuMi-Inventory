Set-StrictMode -Version Latest

function Get-PubspecVersion {
    param([string]$PubspecPath)
    $content = Get-Content -Path $PubspecPath -Raw -Encoding UTF8
    if ($content -match '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?\s*$') {
        return @{
            SemVer = $Matches[1]
            Build  = if ($Matches[2]) { $Matches[2] } else { "1" }
        }
    }
    throw "Failed to parse version from $PubspecPath"
}

function Write-Sha256Sums {
    param(
        [string[]]$FilePaths,
        [string]$OutputPath
    )
    $hashes = $FilePaths | ForEach-Object {
        $h = (Get-FileHash -Path $_ -Algorithm SHA256).Hash.ToLowerInvariant()
        "$h  $(Split-Path $_ -Leaf)"
    }
    Set-Content -Path $OutputPath -Value $hashes -Encoding UTF8
}
