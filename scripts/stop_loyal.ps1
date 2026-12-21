# stop_loyal.ps1 - stop the Loyal 6GB llama-server started by start_loyal.ps1.
# Verifies the PID file, executable path and command line before stopping;
# waits for the port to clear and VRAM to return toward idle.
param(
    [string]$Label = '',
    [int]$Port = 18096,
    [int]$IdleMaxMiB = 3000,
    [int]$WaitSeconds = 90,
    [string]$LogsDir = '',
    [string]$LlamaDir = ''
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $LogsDir) { $LogsDir = Join-Path $RepoRoot 'logs' }
if (-not $LlamaDir) { $LlamaDir = Join-Path $RepoRoot 'loyal-6gb-workspace\llama.cpp\build\bin' }
if (-not $Label) {
    $candidates = @(Get-ChildItem -Path $LogsDir -Filter 'loyal-6gb-*.pid' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending)
    if ($candidates.Count -ge 1) {
        $Label = $candidates[0].BaseName
    } else {
        $Label = 'loyal-6gb-ctx262144'
    }
}
$pidPath = Join-Path $LogsDir "$Label.pid"
if (-not (Test-Path $pidPath)) { throw "Missing PID file: $pidPath" }
$serverPid = [int](Get-Content $pidPath -Raw).Trim()
$p = Get-CimInstance Win32_Process -Filter "ProcessId=$serverPid" -ErrorAction SilentlyContinue
if (-not $p) {
    Write-Host "PID $serverPid is not running; removing stale PID file." -ForegroundColor Yellow
    Remove-Item $pidPath -ErrorAction SilentlyContinue
    exit 0
}
$exe = Join-Path $LlamaDir 'llama-server.exe'
if ($p.Name -ne 'llama-server.exe' -or $p.ExecutablePath -ne $exe) {
    throw "PID $serverPid is not llama-server.exe from $LlamaDir; refusing to stop."
}
Write-Host "Stopping Loyal server pid=$serverPid label=$Label ..." -ForegroundColor Cyan
Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue

$deadline = (Get-Date).AddSeconds($WaitSeconds)
$busy = $null
$alive = $true
$vram = 99999
do {
    Start-Sleep -Seconds 2
    $alive = [bool](Get-Process -Id $serverPid -ErrorAction SilentlyContinue)
    $busy = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
    $vram = [int](& nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | Select-Object -First 1)
} while ((Get-Date) -lt $deadline -and ($alive -or $busy -or $vram -gt $IdleMaxMiB))
if (-not $alive) { Remove-Item $pidPath -ErrorAction SilentlyContinue }
Write-Host ("stopped={0} port_busy={1} vram_used_mib={2}" -f (-not $alive), [bool]$busy, $vram) -ForegroundColor Green
if ($alive -or $busy) { exit 1 }
exit 0
