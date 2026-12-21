# LoyalAI/loyal-6gb on one RTX 4090 + 128 GB RAM - 6.16 GB ternary GGUF audit

Audit of **Loyal 6GB** ([`LoyalAI/loyal-6gb`](https://huggingface.co/LoyalAI/loyal-6gb),
revision `5a1e0aadca6e25468146e0ef18e1f191102de693`, 26.90B parameters,
single 6,163,839,520-byte GGUF, Apache-2.0, base model `Qwen/Qwen3.8-27B`)
on an **RTX 4090 24 GB**, 128 GB DDR5 and an i9-13900K under Windows 11.
Every number in this repository was measured on the reference machine on
2026-12-21 unless explicitly marked upstream; raw JSON, logs, launch configs
and provenance are under
[`results/loyal-2026-12/`](results/loyal-2026-12/).

The model stores ternary decoder weights in a rotated basis, so it requires
**llama.cpp commit `1f1e6cb` + the upstream `runtime/llama-cpp-explicit-post.patch`**
shipped in the model repo. That patched build was compiled and used here
(provenance: [`patches/README.md`](patches/README.md)). The GGUF contains
**400 TQ1_0 tensors** (plus 96 F16, 353 F32, 1 Q3_K, 1 Q2_K) and
`prism.hadamard.sign_mode=explicit-post`.

## Top verdict and TL;DR

**Verdict:** `loyal-6gb.gguf` **loads and produces coherent, tool-capable text
on one RTX 4090** with the patched llama.cpp build, but **the model card's
card-exact 262,144-context launch with f16 KV is pathological on this 24 GB
card**: it fits only with **343 MiB free VRAM** and collapses prefill to
**0.64-0.97 tok/s** (26.6-26.9 s TTFT for 17-26 prompt tokens). Using
**`--cache-type-k q8_0 --cache-type-v q8_0`** at the same 262,144 context
frees **6,678 MiB**, restores normal prefill/decode, and passes the full
correctness gate 5/5. The main caveat after that is quality: the six-problem
reasoning suite failed **0/6 at low/medium/xhigh** because the model spent all
output tokens reasoning on problem E (2^100 digit sum) and never emitted the
final JSON; thinking-off answered 1/6 correctly.

- **Memory (measured at load):** card-exact f16 KV **23,796 MiB used / 343 MiB
  free**; recommended q8_0 KV **17,461 MiB used / 6,678 MiB free** (fresh
  launcher start); both ready in **~6.2 s** (6.18 s / 6.16 s).
- **Correctness gate (q8_0 KV, 262K, reasoning `low`): 5/5 passed** - identity
  observed `I am Qwen, a large language model developed by Alibaba Group.`,
  17x23=391, strict 3-city JSON valid, `is_prime` Python 6/6 local cases,
  3x1024 decode completed.
- **Decode throughput:** **66.75-67.22 tok/s** (mean **66.96**, n=3x1,024
  tokens, unique nonces, `cache_prompt=false`, temp 1.0, top_p 0.95, top_k 20,
  min_p 0, presence_penalty 1.5, seed 42, reasoning `low`).
- **Probes:** tool calling **2/2** at `low` (146 completion tokens, 2.812 s)
  and **2/2** at `xhigh` (245 completion tokens, 4.510 s); default template
  391 (49 tokens, 1.25 s); thinking-off 391 (4 tokens, 0.36 s); **six-problem
  reasoning 0/6** at all three efforts (4,096-token cap hit with empty
  content; `low` also hit an 8,192-token cap at 125.6 s). Thinking-off JSON
  answer was correct only for F=89 (1/6); standalone E (digit sum of 2^100)
  returned **63** (actual 115).
- **Context sweep (q8_0 KV, 262K server, reasoning low):** **5/5 tiers**
  (4K/32K/64K/128K/262K) **OK** with **3/3 needle depths passed** on every
  tier; actual prompts 2,050 / 30,133 / 60,081 / 119,898 / 240,227 tokens
  (4K reserve-capped at 50.05%, others 91.47-91.96%); cold prefill
  1,343.7 / 1,528.7 / 1,437.0 / 1,233.6 / 981.7 tok/s; filled-context decode
  67.00 / 50.45 / 38.73 / 26.05 / 16.19 tok/s; sweep peak VRAM 17,712 used /
  6,427 free MiB; duration 670.11 s. Raw:
  [`results/loyal-2026-12/llamacpp/context-sweep/`](results/loyal-2026-12/llamacpp/context-sweep/).
- **Zero-exit launch path:** at 32,768 ctx with f16 KV the same build loaded
  in 6.19 s with 9,470 / 14,669 MiB VRAM and ran a 54-token prompt at
  91.44 tok/s / 128-token decode at 61.79 tok/s (2.651 s), confirming f16 KV
  itself is not the slow path at lower context (262K f16 exhausts VRAM).
- **OpenCode:** added **`llamacpp-loyal/loyal-6gb`** (base `reasoning_effort:
  xhigh`, variants `low`/`medium`/`xhigh`/`nothink`, tools, 262,144 context,
  text-only) with `opencode debug config` exit 0, `opencode models` listing,
  and `opencode reload` -> `Configuration reloaded`; global default model
  unchanged (`opencode-go/deepseek-v4.1-flash`). Live smoke: base `OK` exit 0
  in 17.04 s, `#nothink` 13.41 s, `#low` 12.59 s, launcher `#medium` 5.08 s
  and clean launcher `#nothink` 16.58 s.

Full report: **[docs/full-audit.md](docs/full-audit.md)** - Engine details:
**[docs/engines/llama-cpp.md](docs/engines/llama-cpp.md)** - Matrix:
**[docs/engines/comparison-matrix.md](docs/engines/comparison-matrix.md)** -
Patch provenance: **[patches/README.md](patches/README.md)**.

## Machine state and caveats

- **Hardware:** NVIDIA GeForce RTX 4090, 24,564 MiB (24,563 MiB usable),
  driver 616.92; 13th Gen Intel Core i9-13900K (24C/32T); 127.7 GiB visible
  RAM (4x32 GiB Corsair CMK64GX5M2B5200C40, rated DDR5-5200, **currently
  running at 4000 MT/s**); Windows 11 Pro Education 10.0.26300.
- **Display:** the RTX 4090 drives the desktop at 1920x1080@60 (Intel UHD 770
  present but idle), so idle VRAM was **1,029-1,032 MiB used** before load.
- **Pre-load state (12:39:09 +07:00):** RAM 38,436 MiB used / 92,328 MiB free,
  commit 55,433 MiB used / 134,458 MiB free, ports 18096-18099 free.
  Full snapshot: `results/loyal-2026-12/llamacpp/machine-state-20261221-preload.txt`.
- **End state (13:19:50 +07:00):** Loyal servers stopped via `loyal.ps1 stop` /
  `stop_loyal.ps1`; no `llama-server` process; ports 18096-18099 free; VRAM
  **895 / 23,244 MiB**; RAM 37,500 MiB used / 93,264 MiB free; commit 52,770
  MiB used (`machine-state-20261221-end.txt`). The earlier NemoChonk `256k-mtp` Strata
  server was stopped via its own launcher at 12:42 before Loyal testing.
- **General caveats:** the f16-KV slowdown is measured but not profiled (near-
  full VRAM/WDDM shared-memory spill is suspected); only llama.cpp is tested
  (no Strata/Basalt/vLLM); no vision (GGUF is text-only); the first checkpoint
  is upstream "still training"; card benchmark numbers are not reproduced;
  single run for several quality probes; context sweep is sequential on one
  server (llama.cpp reported `n_slots=4, kv_unified=true` because `--parallel`
  was not set in the card command).

## Model and engine

| Item | Value |
|---|---|
| Model repo | `LoyalAI/loyal-6gb` revision `5a1e0aadca6e25468146e0ef18e1f191102de693` (HF API, 2026-12-18) |
| File | `loyal-6gb.gguf`, 6,163,839,520 bytes, SHA-256 `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079` (matches `SHA256SUMS`) |
| Architecture | `qwen35`; 65 blocks, embedding 5120, 24 heads / 4 KV heads, key/value length 256, `full_attention_interval=4`, SSM conv 4 / state 128 / group 16 / time-step rank 48 / inner 6144, context 262,144 |
| Tensors | 851 total: 400 `TQ1_0`, 96 `F16`, 353 `F32`, 1 `Q3_K`, 1 `Q2_K` (reported ftype `TQ1_0 - 1.69 bpw ternary`, 26,895,998,464 params in `/v1/models`) |
| Hadamard metadata | `prism.hadamard.version=1`, block size 1024, `normalized-sylvester-walsh-hadamard`, axis `input-last-dimension`, sign mode `explicit-post`, widths `[5120,6144,17408]`, 28,672 sign values, `gdn_v_grouped=true` |
| Engine | `ggml-org/llama.cpp` base commit `1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c` + upstream `llama-cpp-explicit-post.patch` (`ca5c760c...39b6`), Release MSVC 19.44.35216 / CUDA 12.9 / Ninja; `version: 1.1.0-dev (build 1, commit 1f1e6cb)` |
| Build flags | `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=89 -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DGGML_NATIVE=ON`; targets `llama-server`, `llama-bench` |
| Runtime deps | CUDA 12 bin (`cudart64_12.dll`, `cublas64_12.dll`, `cublasLt64_12.dll`) must be on PATH; `start_loyal.ps1` handles it |
| Model card snapshot | `results/loyal-2026-12/llamacpp/upstream-model-card-20261221.md`; metadata dump: `gguf-metadata.json`; provenance: `provenance-20261221.json` |

Raw metadata dump: [`results/loyal-2026-12/llamacpp/gguf-metadata.json`](results/loyal-2026-12/llamacpp/gguf-metadata.json).
The model card's quick-start command uses
`--ctx-size 262144 --gpu-layers 99 --flash-attn on --jinja --reasoning-format deepseek --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 --presence-penalty 1.5`.
The audit scripts add `--alias loyal-6gb`, `--host 127.0.0.1 --port 18096`,
`--threads 16 --threads-batch 16 --batch-size 2048 --ubatch-size 512`,
`--seed 42 --metrics`, and (recommended after this audit) `--cache-type-k q8_0
--cache-type-v q8_0`.

## Launch, VRAM and the f16-vs-q8_0 finding

| Config (262,144 ctx, flash-attn on, ngl 99) | Load to ready | VRAM used / free at ready | Tiny prompt behavior |
|---|---:|---:|---|
| Card-exact: default f16 KV | 6.18 s | **23,796 / 343 MiB** | 17-token prompt: 26.57 s TTFT (**0.64 tok/s**); 26-token prompt: 26.92 s (**0.97 tok/s**); 2-token decodes 30.85 / 35.80 tok/s (too short to be throughput) |
| Recommended here: `q8_0` KV | 6.16 s | **17,461 / 6,678 MiB** (fresh launcher start) | after warm-up (session smoke): 26-token prompt 621 ms (41.86 tok/s), 78-token 496 ms (157.27 tok/s), 128-token decode 65.30 tok/s |

The card-exact run's engine log recorded the pathological prompt processing
twice (`server-stderr-loyal-ctx262144-f16-with-requests.txt`); VRAM after the
two requests was 23,869/270 MiB and 23,871/268 MiB. Server logs also show the
card command's default `--fit` warning
(`failed to fit params to free device memory: n_gpu_layers already set by user
to 99, abort`), `n_slots = 4, n_ctx_slot = 262144, kv_unified = 'true'`, and
`chat template supports preserving reasoning, it is enabled by default`.
`/props` reported `modalities = {vision:false, video:false, audio:false}`,
`supports_tools=true`, `supports_parallel_tool_calls=true`,
`reasoning_effort_levels = ["low","medium","xhigh"]` with `minimal/high/max`
rejected, and default sampling `temp 1.0, top_p 0.95, top_k 20, min_p 0,
presence_penalty 1.5` matching the launch config. Verbose load (`-lv 4`,
q8_0) showed `offloaded 66/66 layers to GPU`, `CUDA0 KV buffer size =
8704.00 MiB`, `loaded 400 Hadamard-folded weight(s) (0 inverse-lookup) using
1 rotation(s) and 3 sign vector(s)`, `CUDA0 model buffer size = 5469.84 MiB`,
`CUDA0 RS buffer size = 598.50 MiB`, `CUDA0 compute buffer size = 1384.02 MiB`,
`CPU_Mapped model buffer size = 397.85 MiB`, graph nodes 5,498
(`verbose-load-ctx262144-q8kv.txt`). The f16 and q8_0 runs are sequential
observations, **not a controlled A/B** (different time, same server flags
except KV type).

## Correctness gate and throughput (q8_0 KV, 262K, reasoning low)

Raw: [`results/loyal-2026-12/llamacpp/cross-engine-eval-llamacpp-20261221-124532.json`](results/loyal-2026-12/llamacpp/cross-engine-eval-llamacpp-20261221-124532.json),
console: `cross-engine-eval-console.txt`. Sampling: identity temperature 0;
other probes and decode temperature 1.0, top_p 0.95, top_k 20, min_p 0,
presence_penalty 1.5, seed 42; `cache_prompt=false`; SSE usage.

| Check | Result | Observed |
|---|---|---|
| Identity / template sanity | **PASS** | `I am Qwen, a large language model developed by Alibaba Group.` (no special-token leak) |
| 17 x 23 reasoning | **PASS** | `391` (54 completion tokens) |
| Strict JSON 3-city schema | **PASS** | Valid 3-object array with keys city/country/population_millions/timezone |
| `is_prime` Python + local 6 cases | **PASS (6/6)** | `def is_prime(n)` executed locally: 1,2,17,21,97,100 all correct |
| Baseline decode 3x1,024 unique nonces | **PASS** | **67.216 / 66.753 / 66.899 tok/s** (mean **66.96**, range 66.75-67.22, walls 15.781/15.859/15.844 s); all `finish_reason=length`; prefill 172-176 tok/s on 87-88-token prompts |

The correctness gate's `all_checks_passed` is `true`.

## Model-specific probes

Raw: [`results/loyal-2026-12/llamacpp/probes-llamacpp-20261221-124637.json`](results/loyal-2026-12/llamacpp/probes-llamacpp-20261221-124637.json),
console: `probes-console.txt`. Same recommended sampling and `presence_penalty
1.5`; reasoning arms `low`, `medium`, `xhigh`; six-problem max tokens 4,096.

| Probe | Result | Notes |
|---|---|---|
| Identity at `low` | PASS | `I am Qwen, a large language model developed by Alibaba Group.` (113 completion tokens, 2.375 s) |
| Six-problem suite at `low` | **FAIL 0/6** | Hit 4,096-token cap, empty content, `finish_reason=length`; 62.188 s; reasoning got stuck on problem E (2^100 digit sum) |
| Six-problem at `medium` | **FAIL 0/6** | 4,096-token cap, empty content, 61.734 s |
| Six-problem at `xhigh` | **FAIL 0/6** | 4,096-token cap, empty content, 62.016 s |
| Six-problem `low` at 8,192 cap | **FAIL 0/6** | `six-problem-low-max8192.json`: 8,192 completion tokens, 125.6 s, empty content, still looping on 2^100 |
| Tool calling (two tools, `low`) | **PASS 2/2** | `get_weather(Tokyo,celsius)` + `read_file(README.md)`; 146 completion tokens (341 reasoning chars), 2.812 s, `finish_reason=tool_calls` |
| Tool calling (two tools, `xhigh`) | **PASS 2/2** | same two correct calls; 245 completion tokens (792 reasoning chars), 4.510 s, `finish_reason=tool_calls` (`quality-followups-20261221.json`) |
| Default template (no `chat_template_kwargs`) | **PASS** | `391`; 49 completion tokens (85 reasoning chars), 1.25 s; thinking on + xhigh default confirmed |
| Thinking off (`enable_thinking=false`) | **PASS** | `391`; 4 completion tokens, no reasoning, 0.36 s |
| Six-problem thinking off | **FAIL 1/6** | `six-problem-variants.json` C: valid JSON `{A:467,B:5,C:237,D:100,E:6495,F:89}`, only F=89 matches expected (A=401,B=4,C=269,D=385,E=115,F=89) |
| E-only thinking off | **WRONG** | Returned `63`; actual digit sum of 2^100 is **115** (3 completion tokens) |

Controls (`six-problem-variants.json`): greedy temp 0 + presence 1.5 still hit
the 4,096 cap (62.0 s); temp 1.0 + presence 0 also hit the cap (60.5 s). The
six-problem failure is therefore not caused by presence penalty or
temperature, and the E-only probe confirms a model arithmetic/instruction
limitation rather than a harness error. Follow-ups (`quality-followups-20261221.json`,
`five-problem-low-max5120.json`): a five-problem suite without E at `low`
hit the 4,096 cap (61.98 s, 0/5; reasoning tail had C=269, D=385, F=89 and was
ready to emit JSON), a fresh 5,120-token run truncated at 11,375 reasoning
chars / 77.42 s (0/5), and thinking-off five-problem hit the 1,024 cap with
reasoning-like content (2,614 chars, 0/5). The model is a 1.69-bpw ternary 27B
checkpoint; card benchmarks (IFEval 91.8, IFBench 75.9, tau2-bench 82.4,
BFCL v3 76.2, BFCL v4 75.0, tau3-bench 84.2) are upstream claims on different
harnesses and were **not reproduced** here.

## Context sweep

Sweep run started 12:55:40 +07:00 on the q8_0-KV 262,144-context server
(`engine=llamacpp`, model `loyal-6gb`), core 5-point ladder 4,096 / 32,768 /
65,536 / 131,072 / 262,144 tokens, 92% fill target (acceptance 90-95%; 4K is
capped by reserve headroom), 3-depth needle facts at 10/50/90%, filled-context
decode 256 tokens, warm prefix append ~1,000 tokens, reasoning `low`,
temperature 1.0, top_p 0.95, top_k 20, min_p 0, presence_penalty 1.5,
`cache_prompt=false` for cold passes. Results: table below; raw sweep JSON,
Markdown and sampler CSV/summary are in the results directory.

| Tier (ctx) | Actual prompt tokens (fill) | Cold prefill tok/s (TTFT) | 3-depth needles (10/50/90%) | Filled-context decode tok/s (256 tok) | Warm-append prefill tok/s (delta prompt tokens) | VRAM peak used / min free MiB | Tier time |
|---|---:|---:|---|---:|---:|---:|---:|
| 4K (4,096) | 2,050 (50.05%, reserve-capped) | 1,343.7 (1.609 s) | **3/3 PASS** | 67.00 | 1,366.3 (+898) | 17,575 / 6,564 | 31.6 s |
| 32K (32,768) | 30,133 (91.96%) | 1,528.7 (19.829 s) | **3/3 PASS** | 50.45 | 1,238.7 (+909) | 17,576 / 6,563 | 52.4 s |
| 64K (65,536) | 60,081 (91.68%) | 1,437.0 (42.156 s) | **3/3 PASS** | 38.73 | 1,085.0 (+904) | 17,603 / 6,536 | 84.4 s |
| 128K (131,072) | 119,898 (91.47%) | 1,233.6 (97.813 s) | **3/3 PASS** | 26.05 | 859.5 (+906; 970 tok stop, WARM_ACK present) | 17,603 / 6,536 | 157.7 s |
| 256K/262K (262,144) | 240,227 (91.64%) | 981.7 (245.968 s) | **3/3 PASS** | 16.19 | 626.8 (+909; hit 1,024-token cap) | 17,712 / 6,427 | 344.1 s |

**Sweep summary:** **5/5 tiers OK**, **5/5 passed all 3 needle depths**; all six
expected facts parsed from final `content` on every tier; total duration
670.11 s (~11 min 10 s). Cold completions 217-224 tokens; cold prefill peaked
at 1,528.7 tok/s (32K) and fell to 981.7 tok/s at 240,227 tokens; filled-context
decode fell from 67.00 tok/s (4K) to 16.19 tok/s (262K). Server-side prefill
rates are shown (`server_prefill_tok_s`); client-derived rates are slightly
lower due to TTFT overhead (e.g. 4K 1,274.1 vs 1,343.7, 32K 1,519.6 vs
1,528.7, 64K 1,425.2 vs 1,437.0). Sampler (300 one-second samples): peak total
GPU used **17,832 MiB**, peak llama process VRAM 16,817.3 MiB, peak process
working set 15,340.4 MiB / private 27,455.9 MiB, peak system RAM used
**52,770.2 MiB** (min available 77,993.7 MiB), sweep VRAM snapshots peak power
416.54 W / 71 C (4K tier). Warm-append outputs for 4K/32K/64K/262K hit the
1,024-token cap in reasoning (`finish_reason=length`, no `WARM_ACK` in
content); 128K stopped at 970 tokens with `WARM_ACK` present. Raw:
`context-sweep-20261221-125540.json` / `.md`,
`resources-ctx262k-q8kv-sweep.csv` / `-summary.json`.

## OpenCode and usage

OpenCode config (`C:\Users\MSI\.config\opencode\opencode.jsonc`, backed up as
`opencode.jsonc.bak-before-loyal-6gb-20261221`) now has:

- provider **`llamacpp-loyal`** at `http://127.0.0.1:18096/v1`, apiKey `local`
- model **`llamacpp-loyal/loyal-6gb`** (`modelID: loyal-6gb`, limit 262,144
  context / 32,768 output, tools true, text-only, reasoning field
  `reasoning_content`), base body
  `chat_template_kwargs.reasoning_effort=xhigh`; variants **`low`**,
  **`medium`**, **`xhigh`**, **`nothink`**.
- Validation: `opencode debug config` exit 0, `opencode models` lists the new
  entry, `opencode reload` -> `Configuration reloaded`; global default model
  remains `opencode-go/deepseek-v4.1-flash`.

One-file launcher at repo root:

```powershell
cd D:\Github\loyal-6gb-rtx4090-audit

.\loyal.ps1                 # interactive menu
.\loyal.ps1 start -Run      # q8_0 KV, 262144 ctx (dry run without -Run)
.\loyal.ps1 status
.\loyal.ps1 ask "Reply with exactly: OK"              # default xhigh thinking
.\loyal.ps1 ask "Reply with exactly: OK" -Variant low # or low/medium/nothink
.\loyal.ps1 logs -Lines 40
.\loyal.ps1 stop
```

Direct OpenCode commands while the server is running:

```powershell
opencode run --standalone --auto -m llamacpp-loyal/loyal-6gb "Reply with exactly: OK"
opencode run --standalone --auto -m llamacpp-loyal/loyal-6gb#nothink "Reply with exactly: OK"
```

Card-exact reproduction (expect the pathological f16-KV prefill):

```powershell
.\scripts\start_loyal.ps1 -Context 262144 -KvType f16 -Label loyal-6gb-ctx262144-f16 -Run
```

Stop only the server you started with `.\loyal.ps1 stop` (it verifies PID,
executable path and waits for port 18096/VRAM); do not stop unrelated apps.
Default launcher start/stop smoke is recorded in `launcher-start-ctx262144-q8kv.txt`,
`status-ctx262144-q8kv-after-start.txt`, and `launcher-stop-ctx262144-q8kv.txt`
(ready 6.16 s, VRAM 17,461 / 6,678 MiB at ready, stop exit 0).
Live OpenCode smoke output is in `results/loyal-2026-12/opencode-smoke/`:
`llamacpp-loyal/loyal-6gb` (base xhigh) returned `OK` exit 0 in 17.04 s,
`#nothink` in 13.41 s and `#low` in 12.59 s; `loyal.ps1 ask` returned `OK`
exit 0 in 5.08 s (`#medium`) and 16.58 s (clean `#nothink` redirect).

## Repository layout

| Path | Contents |
|---|---|
| [`loyal.ps1`](loyal.ps1) | One-file launcher/helper: menu, start/stop/status/logs/ask, default q8_0 KV at 262,144 context |
| [`scripts/start_loyal.ps1`](scripts/start_loyal.ps1), [`scripts/stop_loyal.ps1`](scripts/stop_loyal.ps1) | Server start/stop with readiness/VRAM checks, log/launch JSON, safe PID verification |
| [`scripts/loyal_probes.py`](scripts/loyal_probes.py) | Identity, six-problem at low/medium/xhigh, tool calls, default-template and thinking-off probes |
| [`scripts/run_cross_engine_eval.py`](scripts/run_cross_engine_eval.py) | Correctness gate 5 checks + 3x1,024 decode baseline (Loyal defaults: presence 1.5, top_p 0.95, top_k 20, min_p 0) |
| [`scripts/run_context_sweep.py`](scripts/run_context_sweep.py) | Calibrated 5-tier long-context sweep with 3-depth needles, filled-context decode and warm append |
| [`scripts/gguf_metadata.py`](scripts/gguf_metadata.py) | Stdlib GGUF metadata/tensor-type/hash dump |
| [`scripts/sample-resources.ps1`](scripts/sample-resources.ps1) | GPU/RAM sampler CSV+summary around the sweep |
| [`patches/llama-cpp-explicit-post.patch`](patches/llama-cpp-explicit-post.patch), [`patches/README.md`](patches/README.md) | Upstream patch copy and engine provenance |
| [`docs/full-audit.md`](docs/full-audit.md) | Full audit report: setup, tests, tables, limitations |
| [`docs/engines/llama-cpp.md`](docs/engines/llama-cpp.md) | Engine build/flags/placement/results details |
| [`docs/engines/comparison-matrix.md`](docs/engines/comparison-matrix.md) | Local measurements vs upstream card claims |
| [`AGENTS.md`](AGENTS.md) | Operator guide and measurement protocol for future work |
| `results/loyal-2026-12/` | Raw evidence: JSON, logs, launch configs, props/models, sampler CSV, OpenCode smoke |

## Artifact index

- `results/loyal-2026-12/llamacpp/gguf-metadata.json` - GGUF keys/tensor types/SHA-256.
- `results/loyal-2026-12/llamacpp/provenance-20261221.json` - model/engine/build/machine provenance.
- `results/loyal-2026-12/llamacpp/launch-loyal-ctx262144.json`, `launch-loyal-ctx262144-q8kv.json`, `server-stderr-*`, `props-*`, `models-*`, `metrics-*`.
- `results/loyal-2026-12/llamacpp/context-sweep/` - calibrated sweep JSON + Markdown + console.
- `results/loyal-2026-12/llamacpp/cross-engine-eval-llamacpp-20261221-124532.json` - gate + baseline decode.
- `results/loyal-2026-12/llamacpp/probes-llamacpp-20261221-124637.json`, `six-problem-low-max8192.json`, `six-problem-variants.json` - quality probes.
- `results/loyal-2026-12/llamacpp/quality-followups-20261221.json`, `five-problem-low-max5120.json` - five-problem/tool-xhigh follow-ups.
- `results/loyal-2026-12/llamacpp/ctx32768-f16-smoke.json`, `verbose-load-ctx262144-q8kv.txt` - 32K f16 diagnostic and verbose load.
- `results/loyal-2026-12/llamacpp/resources-ctx262k-q8kv-sweep.csv` + `-summary.json` - sampler.
- `results/loyal-2026-12/llamacpp/machine-state-20261221-preload.txt`, `machine-state-20261221-end.txt` - machine state.
- `results/loyal-2026-12/opencode-smoke/` - OpenCode config validation, `live-smoke-summary.json` and `live-*.txt` transcripts.
