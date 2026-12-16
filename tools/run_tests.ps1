# 运行全部自检（tests/unit/**/*_selfcheck.gd），逐个 headless 执行并汇总。
# 用法: powershell -File tools/run_tests.ps1 [-Godot <godot console exe>] [-Filter <名称片段>]
param(
    [string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' }),
    [string]$Filter = ''
)
$project = Split-Path -Parent $PSScriptRoot
$tests = @(Get-ChildItem (Join-Path $project 'tests\unit') -Recurse -Filter *_selfcheck.gd |
    Where-Object { $_.Name -like "*$Filter*" } |
    Sort-Object FullName)
if ($tests.Count -eq 0) {
    Write-Error "No self-checks matched '$Filter'."
    exit 1
}
# 部分负例会刻意尝试缺失资源、错误上下文或损坏的存档，限于对应脚本和次数。
$expectations = Join-Path $project 'tests/fixtures/unit_expected_errors.json'
$expected = Get-Content -LiteralPath $expectations -Encoding UTF8 -Raw -ErrorAction Stop | ConvertFrom-Json
$failed = @()
foreach ($test in $tests) {
    $res = 'res://' + $test.FullName.Substring($project.Length + 1).Replace('\', '/')
    # Godot 遇到资源加载错误后仍可能正常退出并打印 OK，必须同时检查错误输出。
    $lines = & $Godot --headless --path $project -s $res 2>&1 | ForEach-Object { $_.ToString() }
    $rc = $LASTEXITCODE
    $output = $lines -join [Environment]::NewLine
    $ok = ($rc -eq 0) -and ($output -match '(?m)^SMOKE .* OK\b|\bFAILS=0\b') -and
        ($output -notmatch '(?m)^\s*(?:FATAL:|SCRIPT ERROR:|Parse Error:|FAIL\b)|\bFAILS=[1-9]')
    $allowed = $expected.($res.Substring(6))
    foreach ($line in $lines) {
        if ($line -notmatch '^\s*ERROR:\s*(.*)$') { continue }
        $message = $Matches[1]
        if ($allowed.$message -gt 0) {
            $allowed.$message--
        } else {
            $ok = $false
        }
    }
    Write-Host ("{0}  {1}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $res)
    if (-not $ok) { $failed += $res; Write-Host "Godot exit=$rc"; Write-Host $output }
}
Write-Host ("{0}/{1} passed" -f ($tests.Count - $failed.Count), $tests.Count)
if ($failed.Count -gt 0) { exit 1 }
