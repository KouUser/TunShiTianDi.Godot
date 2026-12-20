# Shared by self-checks and both release exports. Prefer an explicit path or GODOT.
param([string]$Godot = $env:GODOT)

$ErrorActionPreference = 'Stop'
if (!$Godot) {
    $exe = 'Godot_v4.8-stable_win64_console.exe'
    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    $Godot = @(
        "$desktop/Godot/$exe"
        "$desktop/Godot_v4.8-stable_win64.exe/$exe"
        "$env:LOCALAPPDATA/TunShiTianDi/Godot-4.8/$exe"
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (!$Godot) { $Godot = 'godot' }
}
$path = (Get-Command -Name $Godot -CommandType Application | Select-Object -First 1).Source
$version = & $path --version
if ($LASTEXITCODE -ne 0 -or $version -notmatch '^4\.8(\.[0-9]+)?\.stable\.') {
    throw "Expected Godot 4.8 stable. Check -Godot or GODOT. Found '$version' at $path"
}
$path
