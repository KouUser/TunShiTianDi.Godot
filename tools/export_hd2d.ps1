# Export with the full Windows template for 3D and Forward+.
param(
    [string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' })
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$folder = Join-Path $root 'build\HD2D'
$player = Join-Path $folder 'TunShiTianDi.exe'
$pack = Join-Path $folder 'TunShiTianDi.pck'
$launcher = Join-Path $folder 'play-village.cmd'
$archive = Join-Path $root 'build\TunShiTianDi-HD2D.zip'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
& $Godot --headless --path $root --export-release 'Windows x86_64' $player
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $pack)) {
    throw "HD-2D export failed ($LASTEXITCODE)"
}
Set-Content -LiteralPath $launcher -Encoding Ascii -Value @(
    '@echo off'
    'start "" "%~dp0TunShiTianDi.exe" -- --hd2d-tour'
)
# Keep local screenshots, saves and old exports out of the published archive.
$relativeFiles = @('README.md', 'CHANGELOG.md', 'LICENSE', 'THIRD_PARTY.md',
    'licenses/Godot-LICENSE.txt', 'licenses/Godot-COPYRIGHT.txt', 'licenses/SourceHanSerif-OFL.txt',
    'docs/screens/village.png', 'docs/screens/world.png', 'docs/screens/battle.png')
$relativeFiles += 'docs/战利品掉率.md'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$temporary = "$archive.$([guid]::NewGuid().ToString('N')).tmp"
$zip = [IO.Compression.ZipFile]::Open($temporary, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($path in @($player, $pack, $launcher)) {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, [IO.Path]::GetFileName($path)) | Out-Null
    }
    foreach ($entry in $relativeFiles) {
        $path = Join-Path $root $entry
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, $entry) | Out-Null
    }
} finally {
    $zip.Dispose()
}
Move-Item -LiteralPath $temporary -Destination $archive -Force
Get-Item -LiteralPath $player,$pack,$archive | Select-Object FullName,Length
