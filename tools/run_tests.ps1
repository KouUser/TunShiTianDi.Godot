# 运行全部自检（tests/unit/**/*_selfcheck.gd），逐个 headless 执行并汇总。
# 用法: powershell -File tools/run_tests.ps1 [-Godot <godot console exe>] [-Filter <名称片段>]
param(
    [string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' }),
    [string]$Filter = ''
)
$project = Split-Path -Parent $PSScriptRoot
$tests = Get-ChildItem (Join-Path $project 'tests\unit') -Recurse -Filter *_selfcheck.gd | Where-Object { $_.Name -like "*$Filter*" } | Sort-Object FullName
$failed = @()
foreach ($test in $tests) {
    $res = 'res://' + $test.FullName.Substring($project.Length + 1).Replace('\', '/')
    $output = & $Godot --headless --path $project -s $res 2>&1 | Out-String
    $ok = ($LASTEXITCODE -eq 0) -and ($output -match '(?m)^SMOKE .* OK|FAILS=0') -and ($output -notmatch 'SCRIPT ERROR|Parse Error')
    Write-Host ("{0}  {1}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $res)
    if (-not $ok) { $failed += $res; Write-Host $output }
}
Write-Host ("{0}/{1} passed" -f ($tests.Count - $failed.Count), $tests.Count)
if ($failed.Count -gt 0) { exit 1 }
