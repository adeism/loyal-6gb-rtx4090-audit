# start_loyal.ps1 - start LoyalAI/loyal-6gb on patched llama.cpp CUDA for the
# local RTX 4090 audit. Dry run by default; pass -Run to start. Refuses a busy
# port and waits for /health, /v1/models and the VRAM threshold before READY.
param(
    [string]$Exe = '',
    [string]$ModelPath = '',
    [string]$ModelFile = '',
    [string]$LlamaDir = '',
    [string]$CudaBin = '',
    [string]$Alias = 'loyal-6gb',
    [string]$BindHost = '127.0.0.1',
    [int]$Port = 18096,
    [int]$Context = 262144,
    [string]$GpuLayers = '99',
    [int]$Threads = 16,
    [int]$BatchSize = 2048,
    [int]$UbatchSize = 512,
    [ValidateSet('on', 'off', 'auto')]
    [string]$FlashAttn = 'on',
    [ValidateSet('q8_0', 'f16', 'q4_0', 'default')]
    [string]$KvType = 'q8_0',
    [string]$ReasoningFormat = 'deepseek',
    [double]$Temperature = 1.0,
    [double]$TopP = 0.95,
    [int]$TopK = 20,
    [double]$MinP = 0.0,
    [double]$PresencePenalty = 1.5,
    [int]$Seed = 42,
    [string]$ExtraArgs = '',
    [string]$Label = '',
    [int]$ReadyTimeoutSeconds = 600,
    [int]$MinVramMiB = 5000,
    [switch]$Run
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $LlamaDir) { $LlamaDir = Join-Path $RepoRoot 'loyal-6gb-workspace\llama.cpp\build\bin' }
if (-not $Exe) { $Exe = Join-Path $LlamaDir 'llama-server.exe' }
if (-not $CudaBin) {
    $cudaCandidates = @($env:CUDA_PATH, 'C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.9', 'C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.4')
    foreach ($c in $cudaCandidates) {
        if ($c -and (Test-Path (Join-Path $c 'bin\cudart64_12.dll'))) { $CudaBin = Join-Path $c 'bin'; break }
    }
}
if (-not $CudaBin -or -not (Test-Path (Join-Path $CudaBin 'cudart64_12.dll'))) { throw 'CUDA 12 runtime bin not found; pass -CudaBin.' }
if (-not $ModelPath) {
    if (-not $ModelFile) { $ModelFile = 'loyal-6gb.gguf' }
    $ModelPath = Join-Path $RepoRoot "loyal-6gb-workspace\model\$ModelFile"
}
if ($Context -lt 1) { throw "Invalid Context '$Context'." }
if ($Port -lt 1 -or $Port -gt 65535) { throw "Invalid Port '$Port'." }
if (-not $Label) { $Label = "loyal-6gb-ctx$Context" }

$logs = Join-Path $RepoRoot 'logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$outLog = Join-Path $logs "$Label-stdout.log"
$errLog = Join-Path $logs "$Label-stderr.log"
$pidPath = Join-Path $logs "$Label.pid"
$cfgPath = Join-Path $logs "$Label-launch.json"

$required = @($Exe, $ModelPath, (Join-Path $LlamaDir 'ggml-cuda.dll'))
foreach ($p in $required) {
    if (-not (Test-Path $p)) { throw "Missing required file: $p" }
}

$busy = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($busy) {
    if ($Run) { throw "Port $Port is already in use (pid $($busy[0].OwningProcess)); refusing to start." }
    Write-Host "Port $Port is already in use (pid $($busy[0].OwningProcess))." -ForegroundColor Yellow
}

$argsList = @(
    '--model', $ModelPath,
    '--alias', $Alias,
    '--host', $BindHost,
    '--port', "$Port",
    '--ctx-size', "$Context",
    '--gpu-layers', "$GpuLayers",
    '--threads', "$Threads",
    '--threads-batch', "$Threads",
    '--batch-size', "$BatchSize",
    '--ubatch-size', "$UbatchSize",
    '--flash-attn', $FlashAttn,
    '--jinja',
    '--reasoning-format', $ReasoningFormat,
    '--temp', "$Temperature",
    '--top-p', "$TopP",
    '--top-k', "$TopK",
    '--min-p', "$MinP",
    '--presence-penalty', "$PresencePenalty",
    '--seed', "$Seed",
    '--metrics'
)
if ($KvType -and $KvType -ne 'default') {
    $argsList += @('--cache-type-k', $KvType, '--cache-type-v', $KvType)
}
if ($ExtraArgs) {
    $extra = $ExtraArgs -split '\s+' | Where-Object { $_ -ne '' }
    $argsList += $extra
}

$modelInfo = Get-Item $ModelPath
$launch = [ordered]@{
    engine_label = 'llama.cpp-1f1e6cb-explicit-post-loyal-6gb'
    llama_base_commit = '1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c'
    patch = 'runtime/llama-cpp-explicit-post.patch (upstream model repo)'
    quant = 'TQ1_0 ternary decoder + Q3_K head + Q2_K embeddings (6.16 GB)'
    alias = $Alias
    exe = $Exe
    args = $argsList
    model = $ModelPath
    model_bytes = $modelInfo.Length
    model_sha256_expected = 'fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079'
    context = $Context
    kv_type = if ($KvType -and $KvType -ne 'default') { $KvType } else { 'default (f16)' }
    gpu_layers = $GpuLayers
    flash_attn = $FlashAttn
    threads = $Threads
    batch_size = $BatchSize
    ubatch_size = $UbatchSize
    reasoning_format = $ReasoningFormat
    sampling_defaults = [ordered]@{
        temperature = $Temperature
        top_p = $TopP
        top_k = $TopK
        min_p = $MinP
        presence_penalty = $PresencePenalty
        seed = $Seed
    }
    port = $Port
    host = $BindHost
    started_at = (Get-Date).ToString('s')
}
$launch | ConvertTo-Json -Depth 6 | Set-Content $cfgPath -Encoding utf8

Write-Host 'LoyalAI/loyal-6gb local audit server (patched llama.cpp)' -ForegroundColor Cyan
Write-Host "  quant     : TQ1_0 ternary decoder + Q3_K head + Q2_K embeddings"
Write-Host "  alias     : $Alias"
Write-Host "  url       : http://$BindHost`:$Port/v1"
$kvLabel = if ($KvType -and $KvType -ne 'default') { $KvType } else { 'f16 default' }
Write-Host "  context   : $Context ; ngl=$GpuLayers ; flash-attn=$FlashAttn ; kv=$kvLabel"
Write-Host "  sampling  : temp=$Temperature top_p=$TopP top_k=$TopK min_p=$MinP presence_penalty=$PresencePenalty seed=$Seed"
Write-Host "  engine    : $Exe (CUDA bin: $CudaBin)"
Write-Host "  config    : $cfgPath"
Write-Host "  stdout    : $outLog"
Write-Host "  stderr    : $errLog (llama.cpp logs go to stderr)"
Write-Host "  command   : $Exe $($argsList -join ' ')"

if (-not $Run) {
    Write-Host 'DRY RUN: nothing started. Re-run with -Run.' -ForegroundColor Yellow
    exit 0
}

$env:PATH = $LlamaDir + ';' + $CudaBin + ';' + $env:PATH
Remove-Item $outLog, $errLog, $pidPath -ErrorAction SilentlyContinue
$started = Get-Date
$proc = Start-Process -FilePath $Exe -ArgumentList $argsList -WorkingDirectory $LlamaDir -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $outLog -RedirectStandardError $errLog
$proc.Id | Set-Content $pidPath -Encoding ascii

$deadline = (Get-Date).AddSeconds($ReadyTimeoutSeconds)
$ready = $false
$lastVram = 0
while ((Get-Date) -lt $deadline) {
    if ($proc.HasExited) { break }
    Start-Sleep -Seconds 2
    try {
        $health = Invoke-WebRequest "http://$BindHost`:$Port/health" -TimeoutSec 5 -UseBasicParsing
        if ($health.StatusCode -ne 200) { continue }
        $models = Invoke-RestMethod "http://$BindHost`:$Port/v1/models" -TimeoutSec 5
        if (-not $models.data[0].id) { continue }
        $lastVram = [int](& nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | Select-Object -First 1)
        if ($lastVram -ge $MinVramMiB) { $ready = $true; break }
    } catch { }
}

if (-not $ready) {
    Write-Host "Loyal server did not become ready (pid $($proc.Id), exited=$($proc.HasExited), vram=${lastVram} MiB)." -ForegroundColor Red
    if (Test-Path $outLog) { Get-Content $outLog -Tail 20 | ForEach-Object { "out| $_" } }
    if (Test-Path $errLog) { Get-Content $errLog -Tail 60 | ForEach-Object { "err| $_" } }
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item $pidPath -ErrorAction SilentlyContinue
    exit 1
}

Start-Sleep -Seconds 2
$loadSeconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 2)
$m = (Invoke-RestMethod "http://$BindHost`:$Port/v1/models" -TimeoutSec 10).data[0]
$used = [int](& nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | Select-Object -First 1)
$free = [int](& nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits | Select-Object -First 1)
Write-Host ("READY pid={0} model={1} load_seconds={2} vram_used={3} MiB vram_free={4} MiB url=http://{5}:{6}/ config={7}" -f $proc.Id, $m.id, $loadSeconds, $used, $free, $BindHost, $Port, $cfgPath) -ForegroundColor Green
exit 0
