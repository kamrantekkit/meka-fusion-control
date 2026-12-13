# tools/test.ps1
# Runs the local CraftOS-PC headless test suite (sim/run_sim.lua).
param(
    [string]$Script = "sim/run_sim.lua"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$Candidates = @(
    "C:\Program Files\CraftOS-PC\CraftOS-PC_console.exe",
    "C:\Program Files\CraftOS-PC\CraftOS-PC.exe"
)

$Exe = $Candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Exe) {
    Write-Error "CraftOS-PC not found in C:\Program Files\CraftOS-PC."
    exit 1
}

$DataDir = Join-Path $RepoRoot ".craftos"
if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir | Out-Null
}

Write-Host "Running $Script in CraftOS-PC ($Exe)..."
& $Exe --headless -d $DataDir --mount-ro "/repo=$RepoRoot" --exec "shell.run('/repo/$Script'); os.shutdown()"
exit $LASTEXITCODE
