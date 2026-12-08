# Zips the addon for sharing: AddOns\LAGDeathRattles_v<version>.zip
#
# The zip holds a top-level LAGDeathRattles\ folder, so players unpack it straight into
# their Interface\AddOns folder. Left out: anything starting with "." (.git, .gitignore,
# .github, .vscode, ...) and this script itself. The version comes from the .toc file.
#
# Run from anywhere:   powershell -ExecutionPolicy Bypass -File make-zip.ps1

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$addonDir  = $PSScriptRoot
$addonName = Split-Path $addonDir -Leaf
$toc       = Join-Path $addonDir "$addonName.toc"

$versionLine = Select-String -Path $toc -Pattern '^##\s*Version:\s*(.+)$' | Select-Object -First 1
if (-not $versionLine) { throw "No '## Version:' line found in $toc" }
$version = $versionLine.Matches[0].Groups[1].Value.Trim()

# The version is also set in Core.lua; refuse to zip if the two disagree.
$core = Join-Path $addonDir 'Core.lua'
$coreLine = Select-String -Path $core -Pattern '^LDR\.version\s*=\s*"([^"]+)"' | Select-Object -First 1
if ($coreLine) {
    $coreVersion = $coreLine.Matches[0].Groups[1].Value
    if ($coreVersion -ne $version) {
        throw "Version mismatch: $addonName.toc says $version, Core.lua says $coreVersion. Update both, then run again."
    }
}

$zipPath = Join-Path (Split-Path $addonDir -Parent) "${addonName}_v$version.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

$scriptName = Split-Path $PSCommandPath -Leaf

# Files to include, relative to the addon folder.
$files = Get-ChildItem -Path $addonDir -Recurse -File -Force | Where-Object {
    $rel   = $_.FullName.Substring($addonDir.Length).TrimStart('\', '/')
    $parts = $rel -split '[\\/]'
    -not ($parts | Where-Object { $_.StartsWith('.') }) -and $rel -ne $scriptName
}

$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in $files) {
        $rel = $file.FullName.Substring($addonDir.Length).TrimStart('\', '/')
        # forward slashes, so the zip unpacks correctly with every tool
        $entryName = ($addonName + '/' + $rel) -replace '\\', '/'
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $file.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
        Write-Host "  + $entryName"
    }
}
finally {
    $zip.Dispose()
}

Write-Host ""
Write-Host "Created $zipPath ($($files.Count) files)"
