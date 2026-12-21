# loyal.ps1 - one-file launcher/helper for LoyalAI/loyal-6gb (patched llama.cpp)
# on the local RTX 4090 audit machine. Windows PowerShell 5.1 compatible.
#
# Usage:
#   .\loyal.ps1                      interactive menu
#   .\loyal.ps1 start [-Context N]   start server (dry run unless -Run is passed separately? see below)
#   .\loyal.ps1 start -Run           start the server
#   .\loyal.ps1 status               server/VRAM/RAM/status
#   .\loyal.ps1 logs [-Lines N]      tail server log
#   .\loyal.ps1 ask "prompt" [-Variant low|medium|xhigh|nothink] [-DryRun]
#   .\loyal.ps1 stop                 stop the server
#
# OpenCode model: llamacpp-loyal/loyal-6gb (base xhigh thinking on; variants
# low/medium/xhigh/nothink). Server defaults: 262144 ctx, q8_0 KV (card-exact
# f16 KV at 262K leaves only 343 MiB free and collapses prefill; pass
# -KvType f16 to reproduce), temp 1.0, top_p 0.95, top_k 20, min_p 0,
# presence_penalty 1.5, seed 42.
param(
    [Parameter(Position = 0)][string]$Action = '',
    [Parameter(Position = 1)][string]$Prompt = '',
    [ValidateSet('', 'low', 'medium', 'xhigh', 'nothink')]
    [string]$Variant = '',
    [int]$Context = 262144,
    [ValidateSet('q8_0', 'f16', 'default')]
    [string]$KvType = 'q8_0',
    [int]$Lines = 40,
    [switch]$Run,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$RepoRoot = $PSScriptRoot
$Scripts = Join-Path $RepoRoot 'scripts'
$Logs = Join-Path $RepoRoot 'logs'
$BaseUrl = 'http://127.0.0.1:18096'
$OpenCodeModel = 'llamacpp-loyal/loyal-6gb'
if (-not (Test-Path $Logs)) { New-Item -ItemType Directory -Force -Path $Logs | Out-Null }

function Get-LoyalPidFile {
    $files = @(Get-ChildItem -Path $Logs -Filter 'loyal-6gb-*.pid' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending)
    if ($files.Count -eq 0) { return $null }
    return $files[0]
}

function Get-LoyalLabel {
    $f = Get-LoyalPidFile
    if ($f) { return $f.BaseName }
    return "loyal-6gb-ctx$Context"
}

function Test-LoyalPort {
    return [bool](Get-NetTCPConnection -LocalPort 18096 -State Listen -ErrorAction SilentlyContinue)
}

function Show-Status {
    $listening = Test-LoyalPort
    $pidFile = Get-LoyalPidFile
    $label = Get-LoyalLabel
    Write-Host '=== Loyal 6GB status ===' -ForegroundColor Cyan
    if (-not $listening) {
        Write-Host "Port 18096 : not listening (no Loyal server running)" -ForegroundColor Yellow
    } else {
        $conn = Get-NetTCPConnection -LocalPort 18096 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
        Write-Host "Port 18096 : listening (pid $($conn.OwningProcess))"
        try {
            $models = Invoke-RestMethod "$BaseUrl/v1/models" -TimeoutSec 5
            $props = Invoke-RestMethod "$BaseUrl/props" -TimeoutSec 5
            $id = $models.data[0].id
            $ctx = $props.default_generation_settings.n_ctx
            Write-Host "API model  : $id (n_ctx=$ctx)"
        } catch {
            Write-Host "HTTP       : /v1/models or /props failed: $($_.Exception.Message)" -ForegroundColor Yellow
        }
        if ($pidFile) {
            Write-Host "Label      : $label (pid file $($pidFile.Name))"
        }
        $vram = & nvidia-smi --query-gpu=memory.used,memory.free --format=csv,noheader,nounits | Select-Object -First 1
        Write-Host "VRAM       : $vram MiB (used, free)"
    }
    $os = Get-CimInstance Win32_OperatingSystem
    $used = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 2)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    Write-Host "RAM        : $used GiB used / $free GiB free"
    Write-Host "OpenCode   : $OpenCodeModel"
    Write-Host "Variants   : low, medium, xhigh, nothink (base = xhigh, thinking on)"
    Write-Host ''
    Write-Host 'Commands:'
    Write-Host '  .\loyal.ps1 start -Run'
    Write-Host '  .\loyal.ps1 ask "Reply with exactly: OK"'
    Write-Host '  opencode run --standalone --auto -m llamacpp-loyal/loyal-6gb "Reply with exactly: OK"'
    Write-Host '  .\loyal.ps1 stop'
}

function Do-Start {
    param([switch]$ForceRun)
    $params = @{ Context = $Context; KvType = $KvType; Label = "loyal-6gb-ctx$Context" }
    if ($Run -or $ForceRun) { $params.Run = $true }
    & (Join-Path $Scripts 'start_loyal.ps1') @params
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Do-Stop {
    $label = Get-LoyalLabel
    & (Join-Path $Scripts 'stop_loyal.ps1') -Label $label
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Do-Ask {
    if (-not $Prompt) { throw 'ask requires a prompt string: .\loyal.ps1 ask "..."' }
    if (-not (Test-LoyalPort)) {
        Do-Start -ForceRun
        if (-not (Test-LoyalPort)) { throw 'Loyal server failed to start.' }
    }
    $model = $OpenCodeModel
    if ($Variant) { $model = "$OpenCodeModel#$Variant" }
    if ($DryRun) {
        Write-Host "DRY RUN: opencode run --standalone --auto -m $model `"$Prompt`""
        exit 0
    }
    # OpenCode writes ANSI reset codes to stderr; under ErrorActionPreference=Stop
    # Windows PowerShell 5.1 would turn that into a terminating NativeCommandError.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $ocOut = & opencode run --standalone --auto -m $model $Prompt 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    foreach ($line in $ocOut) {
        if ($line -is [System.Management.Automation.ErrorRecord]) {
            Write-Host $line.Exception.Message
        } else {
            Write-Host $line
        }
    }
    exit $code
}

function Do-Logs {
    $label = Get-LoyalLabel
    $err = Join-Path $Logs "$label-stderr.log"
    if (-not (Test-Path $err)) {
        Write-Host "No server log found at $err" -ForegroundColor Yellow
        return
    }
    Get-Content $err -Tail $Lines
}

if (-not $Action) {
    while ($true) {
        Write-Host ''
        Write-Host '=== Loyal 6GB launcher ===' -ForegroundColor Cyan
        Write-Host '1) start  2) stop  3) status  4) ask  5) logs  0) exit'
        $choice = Read-Host 'Choose'
        switch ($choice) {
            '1' { Do-Start -ForceRun }
            '2' { Do-Stop }
            '3' { Show-Status }
            '4' {
                $q = Read-Host 'Prompt'
                $v = Read-Host 'Variant (blank=base xhigh; low/medium/xhigh/nothink)'
                if ($v) { $Variant = $v }
                $Prompt = $q
                Do-Ask
            }
            '5' { Do-Logs }
            '0' { exit 0 }
            default { Write-Host 'Unknown choice' -ForegroundColor Yellow }
        }
    }
    exit 0
}

switch ($Action.ToLowerInvariant()) {
    'start' { Do-Start }
    'stop' { Do-Stop }
    'status' { Show-Status }
    'logs' { Do-Logs }
    'ask' { Do-Ask }
    default {
        Write-Host "Unknown action '$Action'. Use start|stop|status|logs|ask or no action for menu." -ForegroundColor Red
        exit 2
    }
}
