# llama.cpp (`1f1e6cb` + `explicit-post` patch) - LoyalAI/loyal-6gb

## Provenance

- **Model:** [`LoyalAI/loyal-6gb`](https://huggingface.co/LoyalAI/loyal-6gb)
  revision `5a1e0aadca6e25468146e0ef18e1f191102de693` (HF API, last modified
  2026-12-18T14:37:42Z), file `loyal-6gb.gguf`, 6,163,839,520 bytes,
  SHA-256 `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079`
  (matches upstream `SHA256SUMS`). License Apache-2.0; base model
  `Qwen/Qwen3.8-27B`. Card snapshot:
  `results/loyal-2026-12/llamacpp/upstream-model-card-20261221.md`.
- **GGUF metadata:** architecture `qwen35`, 65 blocks, embedding 5120,
  24 attention heads / 4 KV heads, key/value length 256,
  `full_attention_interval=4`, SSM conv kernel 4 / state 128 / group 16 /
  time-step rank 48 / inner 6144, context 262,144, `nextn_predict_layers=1`
  (no MTP/speculative path was tested). Tensors: 851 total — **400 TQ1_0**,
  96 F16, 353 F32, 1 Q3_K (output head), 1 Q2_K (embeddings). Prism metadata:
  version 1, block size 1024, `normalized-sylvester-walsh-hadamard`, axis
  `input-last-dimension`, sign mode **`explicit-post`**, sign widths
  `[5120, 6144, 17408]`, 28,672 sign values, `gdn_v_grouped=true`. Full dump:
  `results/loyal-2026-12/llamacpp/gguf-metadata.json`.
- **Required patch:** the model stores its ternary decoder weights in a
  rotated basis, so the card requires building `llama.cpp` at commit
  `1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c`
  (`unicode : fix \p{Lu} and \p{Ll} (#33403)`, 2026-11-30) and applying
  `runtime/llama-cpp-explicit-post.patch` from the model repo (SHA-256
  `ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6`,
  copy at [`patches/llama-cpp-explicit-post.patch`](../../patches/llama-cpp-explicit-post.patch)).
  The patch touches 9 files:
  - `conversion/base.py` — accept `explicit-post` sign mode.
  - `ggml/src/ggml-cuda/{convert.cu,convert.cuh,ggml-cuda.cu,mmvq.cu}` —
    TQ1_0 CUDA conversion/dequant and MMQ exclusion for TQ1_0.
  - `src/llama-context.cpp`, `src/llama-graph.cpp`, `src/llama-model.cpp`,
    `src/llama-model.h` — `prism.hadamard.sign_mode=explicit-post` handling:
    signs multiply the input **after** the Hadamard transform (`W_f = W*H*D`,
    `signs_after`), plus graph verification.
- **Applied patch state:** `git apply --check` exit 0, applied cleanly; patched
  tree diff stat 9 files changed, 199 insertions(+), 7 deletions(-); diff git
  hash `a1bef92bce3f0286843415cd942d5e23af78830f`; `git describe` equivalent
  in build log: `ggml commit: 1f1e6cb-dirty`.
- **Local build:** Release, MSVC 19.44.35216 (VS 2022 BuildTools), CUDA 12.9
  (`nvcc` 12.9.86), CMake 3.28.1, Ninja 1.13.1, flags
  `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=89 -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DGGML_NATIVE=ON`;
  targets `llama-server`, `llama-bench`. `llama-server.exe --version`:
  `version: 1.1.0-dev (build 1, commit 1f1e6cb)`, `built with MSVC
  19.44.35216.0 for Windows AMD64`; `--list-devices`:
  `CUDA0: NVIDIA GeForce RTX 4090 (24563 MiB, 23036 MiB free)`.
- **Runtime note:** the executable needs CUDA 12 runtime DLLs on PATH
  (`cudart64_12.dll`, `cublas64_12.dll`, `cublasLt64_12.dll`); without it the
  process exits `-1073741515`. The first local build used `LLAMA_OPENSSL=ON`
  and linked conda `libssl-3-x64.dll` / `libcrypto-3-x64.dll`; it was rebuilt
  with `-DLLAMA_OPENSSL=OFF` for a clean local dependency set. `start_loyal.ps1`
  adds `C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.9\bin` to PATH.
- **Build log:** `results/loyal-2026-12/llamacpp/build-llama-no-ssl-excerpt.txt`;
  full log in ignored `logs/llama-build-no-ssl.log`; provenance JSON:
  `results/loyal-2026-12/llamacpp/provenance-20261221.json`.

## Launch arguments

Card-recommended base command (quick start in model card):

```text
llama-server --model loyal-6gb.gguf --alias loyal --ctx-size 262144
  --gpu-layers 99 --flash-attn on --jinja --reasoning-format deepseek
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 --presence-penalty 1.5
  --host 127.0.0.1 --port 8080
```

Audit wrapper (`scripts/start_loyal.ps1`) adds: `--alias loyal-6gb`,
`--host 127.0.0.1 --port 18096`, `--threads 16 --threads-batch 16`,
`--batch-size 2048 --ubatch-size 512`, `--seed 42`, `--metrics`.
Default in the wrapper is now `--cache-type-k q8_0 --cache-type-v q8_0`
(recommended workaround measured here); `-KvType f16` reproduces the
card-exact f16-KV server. Launch configs:
`launch-loyal-ctx262144.json` (f16) and `launch-loyal-ctx262144-q8kv.json`.

| Flag | Value (audit) | Notes |
|---|---|---|
| `--ctx-size` | `262144` | Model native context; `/props` n_ctx=262144, `n_ctx_train` 262144 in `/v1/models` meta |
| `--gpu-layers` | `99` | Full offload (weights ~6.16 GB) |
| `--flash-attn` | `on` | Card setting |
| `--jinja` / `--reasoning-format` | `jinja` / `deepseek` | Template supports `reasoning_effort` low/medium/xhigh; reasoning separated into `reasoning_content` in observed streams |
| `--cache-type-k/v` | default f16 (card) or `q8_0` (audit recommended) | See VRAM finding below |
| `--temp` / `--top-p` / `--top-k` / `--min-p` | `1.0` / `0.95` / `20` / `0` | Card recommended; `/props` confirmed exact defaults (top_p stored 0.949999988) |
| `--presence-penalty` | `1.5` | Card start value for conversations/tools; `/props` confirmed |
| `--seed` / `--metrics` | `42` / enabled | Audit additions |
| `--threads` / `--batch-size` / `--ubatch-size` | `16` / `2048` / `512` | Audit additions (i9-13900K P-core threads); not A/B tested |
| `--fit` | card command left default | Log warning: `failed to fit params to free device memory: n_gpu_layers already set by user to 99, abort` |

Server default observed: **`n_slots = 4, n_ctx_slot = 262144,
kv_unified = 'true'`** because `--parallel` was not passed (card command does
not pass it). `/props` modalities: `vision:false, video:false, audio:false`;
chat template caps: tools, parallel tool calls, preserve reasoning, reasoning
effort levels `["low","medium","xhigh"]` (rejects `minimal`, `high`, `max`),
string content, system role, typed content; warning: `chat template supports
preserving reasoning, it is enabled by default (may use more tokens, disable
via --no-reasoning-preserve)`.

## Load and memory evidence

Both servers loaded on the same RTX 4090 24 GB, Windows 11, display on RTX
4090, idle VRAM ~1,029 MiB before load.

| Config (262,144 ctx) | Ready time | VRAM at ready (used/free MiB) | Evidence |
|---|---:|---:|---|
| Card-exact f16 KV | 6.18 s | **23,796 / 343** | `launch-loyal-ctx262144.json`, `server-stderr-loyal-ctx262144-f16-with-requests.txt`, `props-loyal-ctx262144.json` |
| Recommended q8_0 KV | 6.16 s | **17,461 / 6,678** | `launcher-start-ctx262144-q8kv.txt`, `launch-loyal-ctx262144-q8kv.json`, `server-stderr-loyal-ctx262144-q8kv.txt`, `props-loyal-ctx262144-q8kv.json` |

- **f16 KV server (card-exact):** after the first 17-token smoke request,
  VRAM was 23,869 used / 270 free MiB; after the second 26-token request,
  23,871 / 268 MiB. Prompt eval times from the engine log:
  - task 0: prompt eval `26,571.32 ms / 17 tokens (0.64 tok/s)`; eval
    `32.41 ms / 2 tokens (30.85 tok/s)`; total 26.60 s.
  - task 4: prompt eval `26,921.64 ms / 26 tokens (0.97 tok/s)`; eval
    `27.93 ms / 2 tokens (35.80 tok/s)`; total 26.95 s.
  - Log progress lines show 13 tokens taking 19.85 s and 22 tokens 19.58 s —
    the slowdown is already present on tiny prompts, not long context.
- **q8_0 KV server:** fresh load VRAM 17,461 / 6,678 MiB (default launcher
  start; ready 6.16 s); sweep tier snapshots peaked at **17,712 used / 6,427
  free MiB** (sampler 1-second peak total GPU used 17,832 MiB). Host RAM
  during the sweep rose from ~38 GiB used to ~50 GiB used (sampler peak OS RAM
  used 52,770.2 MiB; min available 77,993.7 MiB) while `llama-server` working
  set peaked at 15,340.4 MiB and private bytes at 27,455.9 MiB (mmap/page
  cache + prompt cache); no OOM and no host-RAM pressure.
- **Verbose load (`-lv 4`, q8_0 KV, 262K):** ready 6.17 s, VRAM 17,446 / 6,693
  MiB; `n_layer=64`, `n_layer_all=65`, `n_expert=0` (dense 26.90B active),
  `n_embd=5120`, `n_ff=17408`, `n_head=24`, `n_head_kv=4`, `n_gqa=6`,
  `n_embd_head_k/v=256`, `n_embd_k_gqa/v_gqa=1024`, rope type 40 / linear /
  `freq_base_train=10,000,000`, `n_ctx_train=262144`. Load lines:
  `offloaded 66/66 layers to GPU` (64 repeating + output + one), `CPU_Mapped
  model buffer size = 397.85 MiB`, `CUDA0 model buffer size = 5469.84 MiB`,
  `loaded 400 Hadamard-folded weight(s) (0 inverse-lookup) using 1 rotation(s)
  and 3 sign vector(s)`, `CUDA0 KV buffer size = 8704.00 MiB`,
  `CUDA0 rotation buffer size = 4.25 MiB`, `CUDA0 RS buffer size = 598.50 MiB`,
  `CUDA0 compute buffer size = 1384.02 MiB`, `CUDA_Host compute buffer size =
  300.02 MiB`, `graph: nodes = 5498, splits = 2`, and fit projection
  `16160 MiB device memory vs 23036 MiB free ... will leave 6875 >= 1024 MiB
  of free device memory, no changes needed`. Raw:
  `verbose-load-ctx262144-q8kv.txt` (20,023 bytes).
- **Interpretation (not profiled):** f16 KV at 262,144 uses ~16 GiB KV +
  ~6 GiB weights + compute/CUDA overhead ≈ full 24 GB; with 270–343 MiB free,
  Windows WDDM may spill allocations to shared system memory, causing the
  collapse. Switching only the KV cache to `q8_0` frees ~6.2 GiB and restores
  normal prefill/decode. This is a hypothesis consistent with measurements;
  no GPU profiler trace was captured. f16 and q8_0 numbers are separate runs,
  not a controlled A/B.

## Measured results summary (q8_0 KV, 262K, recommended sampling)

- **Correctness gate 5/5** (reasoning `low`, presence 1.5, temp 1.0, top_p
  0.95, top_k 20, min_p 0, seed 42, `cache_prompt=false`):
  identity `I am Qwen, a large language model developed by Alibaba Group.`;
  17×23=`391`; strict 3-city JSON valid; `is_prime` code passes 6/6 local
  cases; decode 3×1,024 tokens at **66.75–67.22 tok/s** (mean **66.96**,
  walls 15.78–15.86 s, all `finish_reason=length`). Short decode prompts
  87–88 tokens prefilled at 172–176 tok/s. Raw:
  `cross-engine-eval-llamacpp-20261221-124532.json`.
- **Probes:** tool calling **2/2** (146 completion tokens, 2.812 s);
  default-template 391 (49 tokens, 1.25 s); thinking-off 391 (4 tokens,
  0.36 s); six-problem **0/6** at `low`/`medium`/`xhigh` (each truncated at
  4,096 tokens, empty content; ~62 s; low at 8,192 also truncated at 125.6 s);
  thinking-off six-problem JSON only **1/6** (F=89); E-only returned `63`
  instead of 115. Raw: `probes-llamacpp-20261221-124637.json`,
  `six-problem-low-max8192.json`, `six-problem-variants.json`.
- **Sweep:** core 5-tier 4K/32K/64K/128K/262K calibrated sweep: **5/5 tiers
  OK, 3/3 needle depths passed on every tier**, duration 670.11 s. Actual
  prompts 2,050 (4K reserve-capped 50.05%) / 30,133 (91.96%) / 60,081 (91.68%)
  / 119,898 (91.47%) / 240,227 (91.64%) tokens; cold prefill 1,343.7 / 1,528.7
  / 1,437.0 / 1,233.6 / 981.7 tok/s; filled-context decode 67.00 / 50.45 /
  38.73 / 26.05 / 16.19 tok/s; sweep VRAM peak 17,712 / 6,427 MiB; warm append
  prefill 1,366.3 / 1,238.7 / 1,085.0 / 859.5 / 626.8 tok/s with delta prompt
  tokens 898 / 909 / 904 / 906 / 909. Warm-append 128K stopped at 970 tokens
  with `WARM_ACK` present; 4K/32K/64K/262K hit the 1,024-token cap in
  reasoning (`finish_reason=length`, no `WARM_ACK`), so those warm rows
  measure prefix reuse/TTFT/prefill, not final-answer success. Raw:
  `context-sweep/context-sweep-20261221-125540.json` and `.md`.
- **Lower-context f16 diagnostic:** 32,768 ctx with f16 KV (`-Context 32768
  -KvType f16`) loaded in 6.19 s at 9,470 / 14,669 MiB; a 54-token prompt
  prefilled in 590.6 ms (91.44 tok/s) and 128 tokens decoded at 61.79 tok/s
  (wall 2.651 s, thinking off, max_tokens 128 length). This confirms f16 KV is
  not inherently slow; 262K f16's extra KV leaves no VRAM headroom on a 24 GB
  card with display. Not a controlled comparison (prompt, context and effort
  differ). Raw: `ctx32768-f16-smoke.json`.

## Tuning notes and caveats

- **Do not use card-exact f16 KV at 262K on this 24 GB setup** for real work:
  343 MiB free and 0.64–0.97 tok/s prefill make it effectively unusable.
  Use `--cache-type-k q8_0 --cache-type-v q8_0` (default in `loyal.ps1` /
  `start_loyal.ps1`) at 262K. At 32K, f16 KV is fast (see diagnostic), and
  q8_0 KV at 262K passed the 240K-token sweep; lower-context f16 was not
  systematically swept.
- **Quality is the main limitation:** the checkpoint is a 1.69-bpw ternary
  27B model and failed the audit's six-problem math/logic suite at all
  reasoning efforts due to runaway reasoning on problem E; thinking-off
  six-problem JSON scored 1/6 (F=89), E-only answered 63 vs 115, and a
  five-problem suite without E still hit output caps (0/5 at 4096 and 5120
  tokens, reasoning tail had C/D/F correct). Tool calling passed 2/2 at low
  and 2/2 at xhigh, and basic instruction/JSON/code probes passed. Upstream
  card benchmark numbers (IFEval, IFBench, τ², BFCL, τ³) were not reproduced.
- **Reasoning verbosity:** thinking is on by default in the chat template and
  `xhigh` is the template default; high max_tokens budgets are needed for
  reasoning tasks. `reasoning_effort` accepts `low`, `medium`, `xhigh` only;
  `enable_thinking: false` removes reasoning tokens.
- **No vision:** `/props` reports no vision/video/audio modalities; no mmproj
  is loaded (single 6.16 GB GGUF).
- **No MTP tested:** metadata reports `nextn_predict_layers=1` but the card
  does not document speculative decoding; no MTP/draft path was exercised.
- **Runtime:** needs patched llama.cpp; without the `explicit-post` sign
  handling the model cannot be trusted (outputs would not reflect the rotated
  ternary basis). CUDA 12 DLLs must be on PATH. The first build's OpenSSL
  dependency was removed via `LLAMA_OPENSSL=OFF`; keep it off for local use.
- **Not tested:** other engines (Strata, Basalt, vLLM, Unsloth), concurrent
  multi-slot throughput (`n_slots=4` default), lower-context f16 sweep,
  upstream KLD/perplexity comparison, long-form coding/agentic benchmarks,
  and the 350K+ context outside the 262,144 trained context.
