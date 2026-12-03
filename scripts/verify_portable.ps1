param(
    [switch]$CheckDbc,
    [string]$ReplayDataset
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$build = Join-Path $repo 'build'
$dbc = if ($CheckDbc) { 'ON' } else { 'OFF' }
$dataset = if ($ReplayDataset) { (Resolve-Path -LiteralPath $ReplayDataset).Path } else { '' }
cmake -S $repo -B $build "-DCELLVERIQ_CHECK_DBC=$dbc" "-DCELLVERIQ_REPLAY_DATASET=$dataset" -DCMAKE_BUILD_TYPE=Release
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
cmake --build $build --config Release
if ($LASTEXITCODE -ne 0) { throw 'C build failed.' }
ctest --test-dir $build -C Release --output-on-failure
if ($LASTEXITCODE -ne 0) { throw 'CTest failed.' }
