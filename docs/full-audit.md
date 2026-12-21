# Loyal 6GB (LoyalAI/loyal-6gb) on one RTX 4090 + 128 GB RAM - full audit

**Measured:** 2026-12-21 (+07:00), reference machine, Windows 11, RTX 4090
24 GB, 128 GB DDR5 (currently 4000 MT/s), i9-13900K.
**Model:** [`LoyalAI/loyal-6gb`](https://huggingface.co/LoyalAI/loyal-6gb),
revision `5a1e0aadca6e25468146e0ef18e1f191102de693`, single 6,163,839,520-byte
GGUF, SHA-256 `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079`,
Apache-2.0, base model `Qwen/Qwen3.8-27B`, 26.90B parameters, 262,144 native
context. Upstream snapshot: `results/loyal-2026-12/llamacpp/upstream-model-card-20261221.md`.

## 1. Executive summary

Loyal 6GB is a 27B hybrid (SSM + periodic full attention) ternary model stored
as a single 6.16 GB GGUF: 400 `TQ1_0` tensors carry the rotated ternary decoder
weights, with a `Q3_K` output head and `Q2_K` embeddings. Its weights are in a
Hadamard-rotated basis (`prism.hadamard.sign_mode=explicit-post`), so the
upstream card requires `llama.cpp` commit `1f1e6cb` plus the model repository's
`runtime/llama-cpp-explicit-post.patch`. That patched engine was built and
tested here.

- **It works on one RTX 4090**, but only with care about KV-cache memory.
  The model card's exact launch at 262,144 context with default **f16 KV**
  loads in **6.18 s** with **23,796 MiB VRAM used / 343 MiB free**; on this
  card both tiny requests collapsed to **0.64–0.97 tok/s prefill** (26.6–26.9 s
  TTFT for 17–26 prompt tokens) and produced only 2 output tokens at 30.9–35.8
  tok/s. That state is effectively unusable.
- **Switching only the KV cache to `q8_0`** (`--cache-type-k q8_0
  --cache-type-v q8_0`, still 262,144 context) frees ~6.2 GiB: **17,461 used /
  6,678 free MiB** (fresh default launcher start), ready in **6.16 s**. Warm-up short prompts ran at 41.9 /
  157.3 tok/s prefill; 128-token decode at 65.30 tok/s.
- **Correctness gate 5/5 passed** on the q8_0-KV server: identity
  (`I am Qwen, a large language model developed by Alibaba Group.`),
  17×23=391, strict 3-city JSON, `is_prime` Python 6/6 local cases, and 3×1,024
  decode at **66.75–67.22 tok/s (mean 66.96)**. Tool calling passed **2/2**;
  default-template (`xhigh`+thinking) and thinking-off arithmetic returned 391.
- **Quality caveat:** the audit's six-problem suite failed **0/6 at low,
  medium and xhigh**: all three arms hit the 4,096-token cap with empty content
  while reasoning about problem E (sum of digits of 2^100); low also hit an
  8,192-token cap (125.6 s). With thinking off, the model returned a JSON
  object but only **1/6** correct (F=89); a standalone E-only query answered
  `63` instead of 115. The model is not a reliable multi-step arithmetic
  reasoner in this quant, despite passing basic instruction/JSON/tool probes.
- **Long context:** a calibrated 5-tier sweep (4K/32K/64K/128K/262K, q8_0 KV,
  reasoning low, presence 1.5) was run; see Section 9. It checks 3-depth
  multi-needle recall at 10/50/90%, filled-context decode and warm append.

## 2. Hardware and machine state

| Item | Value |
|---|---|
| GPU | NVIDIA GeForce RTX 4090, 24,564 MiB total (24,563 MiB usable), driver 616.92 |
| CPU | 13th Gen Intel Core i9-13900K, 24 cores / 32 logical processors |
| RAM | 127.7 GiB visible; 4×32 GiB Corsair CMK64GX5M2B5200C40 (DDR5-5200 rated), **running at 4000 MT/s** |
| OS | Windows 11 Pro Education 10.0.26300 |
| Display | RTX 4090 drives 1920×1080@60 (+ virtual monitors); Intel UHD 770 present/idle; idle VRAM **1,029–1,032 MiB** |
| Pre-load (12:39:09 +07:00) | RAM 38,436 MiB used / 92,328 MiB free; commit 55,433 / 134,458 MiB free; ports 18096–18099 free; no engine processes |
| End state | See `machine-state-20261221-end.txt`; Loyal server stopped before saving (idle VRAM ~1 GiB expected) |

Machine-state evidence: `results/loyal-2026-12/llamacpp/machine-state-20261221-preload.txt`.
The machine's RAM runs at 4000 MT/s (not the rated 5200) and the RTX 4090
drives the desktop; both are recorded caveats, not changed by this audit.
Before Loyal testing, the external NemoChonk `256k-mtp` Strata server on port
18096 (started 11:57:16, pid 28788) was stopped via its own launcher at 12:42;
no Qwen4/NemoChonk process was active during Loyal tests.

## 3. Model, GGUF and upstream card

- **File:** `loyal-6gb.gguf`, 6,163,839,520 bytes (5.74 GiB), SHA-256
  `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079`; matches
  `SHA256SUMS` from the model repo. HF API revision
  `5a1e0aadca6e25468146e0ef18e1f191102de693`, last modified
  2026-12-18T14:37:42Z.
- **GGUF metadata:** version 3, 851 tensors, 51 metadata keys:
  - architecture `qwen35`; 65 blocks; `embedding_length=5120`;
    `feed_forward_length=17408`; `attention.head_count=24`,
    `head_count_kv=4`; `key_length=256`, `value_length=256`;
    `attention.recurrent_layers` starts `[true,true,true,false,...]`;
    `full_attention_interval=4`; `rope.dimension_sections=[11,11,10,0]`;
    `rope.freq_base=10,000,000`; `nextn_predict_layers=1`.
  - SSM: `conv_kernel=4`, `state_size=128`, `group_count=16`,
    `time_step_rank=48`, `inner_size=6144`.
  - context: `qwen35.context_length=262144`; `/v1/models` meta reported
    `n_ctx_train=262144`, `n_vocab=248320`, `n_params=26,895,998,464`,
    `size=6,152,718,336`, `ftype="TQ1_0 - 1.69 bpw ternary"`.
  - prism/Hadamard: `version=1`, `block_size=1024`,
    `transform="normalized-sylvester-walsh-hadamard"`,
    `axis="input-last-dimension"`, **`sign_mode="explicit-post"`**,
    `weight_names` 400 entries, `sign_widths=[5120,6144,17408]`,
    `sign_values` 28,672 entries (first values ±1), `gdn_v_grouped=true`.
  - tensors: `TQ1_0=400`, `F16=96`, `F32=353`, `Q3_K=1`, `Q2_K=1`.
  - tokenizer: `gpt2` model, pre `qwen35`, eos 248046, bos/padding 248044,
    add_bos/add_eos false; general name metadata `"Hf Latent S200"`,
    size label `"27B"`.
  Full dump: `results/loyal-2026-12/llamacpp/gguf-metadata.json`.
- **Upstream card claims (not reproduced):** first checkpoint, still training;
  ternary weights ~-1/0/+1, 8.7× smaller than 16-bit (53.8 GB); benchmark
  table vs Qwen 3.8 27B and Bonsai 2.5 27B: IFEval **91.8**, IFBench **75.9**,
  τ²-bench **82.4**, BFCL v3 **76.2**, BFCL v4 **75.0** (Non-live AST 84.4,
  Live 78.2, Irrelevance 77.9, Multi-turn 53.0, Memory 69.3), τ³-bench **84.2**.
  Recommended sampling: temperature 1.0, top_p 0.95, top_k 20, min_p 0,
  presence_penalty 1.5 (for tool calls; lower toward 0 if names/IDs mutate);
  thinking on by default (`enable_thinking=false` to disable); supported
  reasoning efforts in the template: `xhigh` (default), `medium`, `low`.

## 4. Engine build and launch

Full details in [engines/llama-cpp.md](engines/llama-cpp.md). Summary:

- Base `ggml-org/llama.cpp` commit `1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c`,
  patch `runtime/llama-cpp-explicit-post.patch` (SHA-256
  `ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6`; copy
  in `patches/`), applied cleanly; 9 files changed, 199 insertions, 7
  deletions; patched diff hash `a1bef92bce3f0286843415cd942d5e23af78830f`.
- Built Release with MSVC 19.44.35216, CUDA 12.9 (nvcc 12.9.86), CMake 3.28.1,
  Ninja 1.13.1: `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=89 -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DGGML_NATIVE=ON`;
  targets `llama-server`, `llama-bench`. `llama-server --version`:
  `1.1.0-dev (build 1, commit 1f1e6cb)`, `built with MSVC 19.44.35216.0`.
- Runtime requires CUDA 12 bin on PATH (`cudart64_12.dll`, `cublas64_12.dll`,
  `cublasLt64_12.dll`); without it the process exits `-1073741515`. A first
  build with `LLAMA_OPENSSL=ON` also required conda SSL DLLs; rebuilt with
  `-DLLAMA_OPENSSL=OFF` (final provenance in `provenance-20261221.json`).
- Launch flags: card command plus `--alias loyal-6gb`, `--host 127.0.0.1
  --port 18096`, `--threads 16 --threads-batch 16`, `--batch-size 2048
  --ubatch-size 512`, `--seed 42`, `--metrics`; q8_0 KV workaround for daily
  use. Full argv and launch JSON:
  `launch-loyal-ctx262144.json` (f16) and `launch-loyal-ctx262144-q8kv.json`.

## 5. Load behavior and memory

| Server config (262,144 context) | Load to ready | VRAM at ready (used/free MiB) | Notes |
|---|---:|---:|---|
| Card-exact f16 KV (`-KvType f16`) | 6.18 s | **23,796 / 343** | 4 slots, unified KV; pathological tiny-prompt prefill |
| Recommended q8_0 KV (`-KvType q8_0`) | 6.16 s | **17,461 / 6,678** | Fresh default launcher start (`launcher-start-ctx262144-q8kv.txt`); 4 slots, unified KV; all tests below use this server config |

- `/props` (both servers): `n_ctx=262144`, `total_slots=4`, chat template
  supports tools, parallel tool calls, preserving reasoning, typed content,
  reason effort `low/medium/xhigh` (minimal/high/max rejected); modalities
  `vision:false, video:false, audio:false`; default sampling params exactly
  temp 1.0, top_p 0.949999988, top_k 20, min_p 0, presence_penalty 1.5,
  repeat_penalty 1.0, frequency_penalty 0.
- Engine logs: `server-stderr-loyal-ctx262144-f16-with-requests.txt`,
  `server-stderr-loyal-ctx262144-q8kv.txt`; `/props` and `/models` snapshots
  are in `props-loyal-*.json`, `models-loyal-*.json`.
- **f16 262K anomaly:** tiny requests show prompt eval 26,571.32 ms / 17
  tokens (0.64 tok/s) and 26,921.64 ms / 26 tokens (0.97 tok/s), with only 2
  output tokens (30.85 / 35.80 tok/s). VRAM after requests: 23,869/270 and
  23,871/268 MiB. Near-zero free VRAM / WDDM spill is the suspected cause
  (not profiler-verified); switching to q8_0 KV eliminates the collapse
  (same q8_0 server: 26-token prompt 621 ms = 41.86 tok/s; 78-token prompt
  496 ms = 157.27 tok/s; 128-token decode 65.30 tok/s).
- **Host RAM:** during the sweep, system RAM rose from ~38 GiB used pre-load
  to ~50 GiB used (~78 GiB free); llama-server working set ~14.3 GiB, private
  ~26.1 GiB. No host RAM pressure; sampler CSV/summary under results.
- **Warning in logs:** `failed to fit params to free device memory:
  n_gpu_layers already set by user to 99, abort` (default `--fit` with
  explicit `--gpu-layers 99`); harmless here. Also
  `chat template supports preserving reasoning, it is enabled by default`.

## 6. Correctness gate (q8_0 KV, 262K, reasoning low)

Raw JSON: `results/loyal-2026-12/llamacpp/cross-engine-eval-llamacpp-20261221-124532.json`.
Sampling: identity temperature 0; others temperature 1.0, top_p 0.95, top_k 20,
min_p 0, presence_penalty 1.5, seed 42, `cache_prompt=false`; max_tokens 1024.

| Check | Passed | Observed / details |
|---|---|---|
| Identity & special-token sanity | **YES** | `I am Qwen, a large language model developed by Alibaba Group.` (content, stop) |
| 17 × 23 = 391 | **YES** | `391`, 54 completion tokens, 157 reasoning chars |
| Strict JSON 3-city schema | **YES** | Valid 3-object JSON array for Tokyo/Lima/Cairo with required keys; no fences/trailing text |
| `is_prime(n)` code + local 6 cases | **YES (6/6)** | Python function executed locally; 1 False, 2 True, 17 True, 21 False, 97 True, 100 False |
| Baseline decode 3×1,024 | **YES** | 67.216 / 66.753 / 66.899 tok/s (mean **66.96**, walls 15.781 / 15.859 / 15.844 s); all `finish_reason=length`; prompt 87/88/87; TTFT 0.562/0.531/0.547 s; prefill 176.4/175.0/172.5 tok/s |

`all_checks_passed: true`. Decode client and server timings agree to ~0.02
tok/s (e.g. 66.90 server vs 66.88 client run 3).

## 7. Model-specific probes and quality

Raw JSON: `probes-llamacpp-20261221-124637.json`, `six-problem-low-max8192.json`,
`six-problem-variants.json`. Sampling defaults as above, max_tokens 4096 for
six-problem arms and 2048 for tools (except variants noted).

| Probe | Result | Measured detail |
|---|---|---|
| Identity `low` | PASS | `I am Qwen, a large language model developed by Alibaba Group.`; 113 completion, 421 reasoning chars, 2.375 s |
| Six-problem `low` | FAIL **0/6** | `finish_reason=length`; 4096 completion, content empty, 7907 reasoning chars, 62.188 s |
| Six-problem `medium` | FAIL **0/6** | 4096 completion, empty content, 8846 reasoning chars, 61.734 s |
| Six-problem `xhigh` | FAIL **0/6** | 4096 completion, empty content, 8266 reasoning chars, 62.016 s |
| Six-problem `low` max 8192 | FAIL **0/6** | 8192 completion, empty content, 16113 reasoning chars, 125.6 s; still looping on 2^100 value |
| Tool calling (2 tools, `low`) | PASS **2/2** | `get_weather{city:Tokyo, unit:celsius}` + `read_file{path:README.md}`; 146 completion (341 reasoning chars), 2.812 s, `finish_reason=tool_calls` |
| Default template (no kwargs) | PASS | `391`, 49 completion (85 reasoning chars), 1.25 s; confirms thinking on + default xhigh |
| Thinking off (`enable_thinking=false`) | PASS | `391`, 4 completion, 0 reasoning chars, 0.36 s |
| Six-problem thinking off | FAIL **1/6** | JSON `{A:467,B:5,C:237,D:100,E:6495,F:89}`; only F=89 correct; 61 completion tokens, 1.28 s |
| E-only thinking off | WRONG | Returned `63` (3 completion tokens); correct digit sum of 2^100 is 115 |
| Controls | FAIL | Greedy temp 0 + presence 1.5 (4096 cap, 62.0 s) and temp 1.0 + presence 0 (4096 cap, 60.5 s) both truncated with empty content |

The model reasons about the six-problem prompt until the token budget is
exhausted; the critical blocker is problem E (2^100), where it repeatedly
hallucinates the decimal value/digit sum. Because content is empty at the cap,
the harness cannot parse a final JSON, so all efforts score 0/6. Controls show
this is not caused by temperature or presence_penalty; the E-only wrong answer
(63 vs 115) shows a model arithmetic limitation. **Follow-ups**
(`quality-followups-20261221.json`, `five-problem-low-max5120.json`): tool
calling at `xhigh` passed **2/2** (245 completion tokens, 792 reasoning chars,
4.51 s); a five-problem version without E at `low` thinking hit the 4,096-token
cap at 61.98 s (reasoning tail had C=269, D=385, F=89 and was ready to emit
JSON) and a fresh 5,120-token run also truncated at 11,375 reasoning chars /
77.42 s (0/5); thinking-off five-problem hit the 1,024 cap with reasoning-like
content (2,614 chars, 0/5). The suite is the audit's own custom probe, not an
upstream benchmark. Upstream card benchmark numbers
(IFEval/BFCL/τ²/τ³) were not reproduced; different tasks/harnesses.

## 8. Throughput

- **Baseline decode:** 3 runs × 1,024 tokens, unique 12-hex nonces,
  `cache_prompt=false`, max_tokens 1024, temp 1.0, top_p 0.95, top_k 20,
  min_p 0, presence_penalty 1.5, seed 42, reasoning `low`: **67.216,
  66.753, 66.899 tok/s**; mean **66.96**, range 0.47 tok/s, walls 15.78–15.86 s.
- **Short-prompt prefill (q8_0 server):** 26 tokens 621 ms (41.86 tok/s,
  cold/warm-up request), 78 tokens 496 ms (157.27 tok/s), 87–88 tokens
  531–562 ms (172.5–176.4 tok/s). Cold first-request overhead included in
  early probe (first request after server load had ~13 s gap before it ran).
- **128-token decode probe:** 65.30 tok/s (1,945 ms) on a 78-token prompt.
- **Long context:** see Section 9 (filled-context decode falls with context).

## 9. Calibrated context sweep

Server: q8_0 KV at 262,144 context, label `loyal-6gb-ctx262144-q8kv`, pid
45,316 (started 12:44:58 +07:00). Sweep started 12:55:40 +07:00, core 5-tier
ladder 4,096 / 32,768 / 65,536 / 131,072 / 262,144, fill target 92% (acceptance
90–95%; 4K capped by 2,048 reserve), 3-depth needle facts at 10/50/90% depth,
filled-context decode 256 tokens, warm prefix append ~1,000 tokens, reasoning
`low`, temp 1.0, top_p 0.95, top_k 20, min_p 0, presence_penalty 1.5,
`cache_prompt=false` for cold passes. Raw:
`results/loyal-2026-12/llamacpp/context-sweep/context-sweep-20261221-125540.json`
and `.md`; console `context-sweep-console.txt`; resource sampler
`resources-ctx262k-q8kv-sweep.csv` + `-summary.json`.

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
lower due to TTFT overhead (e.g. 4K 1,274.1 vs 1,343.7, 32K 1,519.6 vs 1,528.7,
64K 1,425.2 vs 1,437.0). Sampler (300 one-second samples): peak total GPU used
**17,832 MiB**, peak llama process VRAM 16,817.3 MiB, peak process working set
15,340.4 MiB / private 27,455.9 MiB, peak system RAM used **52,770.2 MiB** (min
available 77,993.7 MiB), sweep VRAM snapshots peak power 416.54 W / 71 C (4K
tier). Warm-append outputs for 4K/32K/64K/262K hit the 1,024-token cap in
reasoning (`finish_reason=length`, no `WARM_ACK` in content); 128K stopped at
970 tokens with `WARM_ACK` present. Raw: `context-sweep-20261221-125540.json` /
`.md`, `resources-ctx262k-q8kv-sweep.csv` / `-summary.json`.

Sweep notes:

- Needle scoring used the model's final `content`; all completed tiers passed
  all 3 depths (10%, 50%, 90%) and all 6 expected facts.
- Warm-append responses for 4K, 32K, 64K and 262K hit the 1,024-token output
  cap while reasoning (`finish_reason=length`, no `WARM_ACK` in content); 128K
  stopped at 970 completion tokens with `WARM_ACK` present. Warm metrics still
  measure prefix reuse/TTFT (delta prompt tokens 898-909 vs cold) and prefill
  speed. Filled-context decode hits max_tokens as designed.
- Cold prefill is the server-reported `prefill_tok_s`; client TTFT includes
  network/local overhead. VRAM values are per-tier snapshots around requests,
  not continuous profiler traces; sampler CSV gives 1-second samples.

## 10. VRAM / RAM summary

| State | VRAM used / free (MiB) | RAM used / free (GiB) | Evidence |
|---|---:|---:|---|
| Idle pre-load (12:39) | 1,032 / 23,107 | 37.5 / 90.2 (OS counters) | `machine-state-20261221-preload.txt` |
| After f16 262K load | 23,796 / 343 | — | `launch-loyal-ctx262144.json`, start console output |
| After f16 two tiny requests | 23,871 / 268 | — | `server-stderr-loyal-ctx262144-f16-with-requests.txt` |
| After q8_0 262K load | 17,461 / 6,678 | RAM 43.04 GiB used / 84.66 GiB free | `launcher-start-ctx262144-q8kv.txt`, `status-ctx262144-q8kv-after-start.txt` |
| Sweep peak (q8_0 262K) | 17,712 / 6,427 (sweep snapshots); sampler peak total GPU used 17,832 | peak OS RAM used 52,770.2 MiB (~51.5 GiB) / min free 77,993.7 MiB | sweep JSON + sampler summary |
| Verbose load (q8_0 262K) | 17,446 / 6,693 | — | `launch-loyal-verbose-load-ctx262144-q8kv.json`, `verbose-load-ctx262144-q8kv.txt` |
| 32K f16 diagnostic | 9,470 / 14,669 | — | `ctx32768-f16-smoke.json`, `launch-loyal-ctx32768-f16.json` |
| Idle end after stop (13:19:50) | 895 / 23,244 | RAM 37,500 MiB used / 93,264 MiB free; commit 52,770 MiB used | `machine-state-20261221-end.txt` |

## 11. OpenCode integration and live smoke

Config backup: `C:\Users\MSI\.config\opencode\opencode.jsonc.bak-before-loyal-6gb-20261221`.
Provider/model added: `llamacpp-loyal/loyal-6gb` (modelID `loyal-6gb`, baseURL
`http://127.0.0.1:18096/v1`, apiKey `local`, limit 262,144 context / 32,768
output, tools true, text-only, `reasoningField: reasoning_content`, base body
`chat_template_kwargs.reasoning_effort: xhigh`, variants `low`, `medium`,
`xhigh`, `nothink`). Global default model remains
`opencode-go/deepseek-v4.1-flash`.

- `opencode debug config`: exit 0; effective config shows provider entry and
  model body/variants (`results/loyal-2026-12/opencode-smoke/opencode-debug-config.txt`).
- `opencode models`: exit 0; lists `llamacpp-loyal/loyal-6gb`
  (`opencode-models-before-live.txt`).
- `opencode reload`: `Configuration reloaded`, exit 0.
- Live smoke:

- `opencode run --standalone --auto -m llamacpp-loyal/loyal-6gb "Reply with exactly: OK"`
  → **OK**, exit 0, **17.04 s** (`live-base-xhigh.txt`; raw transcript includes
  a PowerShell NativeCommandError line from opencode's ANSI reset on stderr,
  exit code 0 and final output OK).
- `...#nothink` → **OK**, exit 0, **13.41 s**; `...#low` → **OK**, exit 0,
  **12.59 s**.
- `loyal.ps1 ask "Reply with exactly: OK" -Variant medium` → **OK**, exit 0,
  **5.08 s** (observed in terminal; header in `live-launcher-medium.txt`);
  clean redirected `loyal.ps1 ask ... -Variant nothink` → **OK**, exit 0,
  **16.58 s** (`live-launcher-nothink-clean.txt`,
  `live-launcher-nothink-meta.txt`). A first `loyal.ps1 ask` attempt failed
  under PowerShell 5.1 because OpenCode writes ANSI reset to stderr and
  `$ErrorActionPreference='Stop'` turned it into a terminating
  NativeCommandError; `loyal.ps1` now wraps the native call with
  ErrorActionPreference Continue and returns the real exit code; retests
  exited 0.
- Summarised in `live-smoke-summary.json`. `loyal.ps1 ask` auto-start was not
  exercised here because the server was already running; start/stop scripts
  and `loyal.ps1 stop` were exercised.

## 12. Limitations and untested items

- The f16-KV 262K slowdown mechanism is not profiler-verified; only two tiny
  requests were sent on the f16 server before switching to q8_0 KV. A
  diagnostic 32,768-context f16 server (load 6.19 s, 9,470/14,669 MiB VRAM)
  was normal: 54-token prompt 590.6 ms (91.44 tok/s), 128-token decode
  61.79 tok/s, 2.651 s (`ctx32768-f16-smoke.json`), supporting the
  VRAM-headroom explanation rather than an f16-kernel slowdown. Not a
  controlled comparison (different context/prompt).
- Single machine state: 128 GB DDR5 at 4000 MT/s, display on RTX 4090,
  driver 616.92; results may differ with 5200 MT/s or display on iGPU.
- Sequential single-request tests only; server default `n_slots=4,
  kv_unified=true` was not stress-tested for concurrency. No `--parallel 1`
  comparison.
- Custom quality probes only (cross-engine gate, six-problem suite, two-tool
  call, JSON/code); upstream IFEval/IFBench/BFCL/τ²/τ³, KLD/perplexity,
  long-form coding, agentic tasks, vision (unsupported) and MTP/speculative
  decoding were not tested.
- Only llama.cpp (patched) tested; Strata, Basalt, vLLM, Unsloth Desktop and
  other quants/checkpoints were not tested.
- The model card notes this is the first checkpoint and training is ongoing;
  quality findings here describe this revision/quant at the tested sampling.
- Context sweep used `reasoning low` and 1,024-token output cap; warm-append
  final `WARM_ACK` was not reached due to reasoning length; no high/xhigh
  context sweep was run.

## 13. Conclusions and recommendations

1. **Use the patched llama.cpp build** (`1f1e6cb` + upstream
   `explicit-post` patch) with CUDA 12 runtime on PATH; the model cannot be
   trusted without the rotated-basis sign transform.
2. **Do not run the card-exact f16 KV at 262,144 context for actual work on a
   24 GB RTX 4090 here** (343 MiB free; prefill 0.64–0.97 tok/s). Set
   `--cache-type-k q8_0 --cache-type-v q8_0` at 262,144 (6,678 MiB free;
   gate 5/5; ~67 tok/s decode), which is the default in `loyal.ps1` /
   `start_loyal.ps1`; use `-KvType f16` only to reproduce the finding.
3. **Treat quality as limited for math/logic:** basic instruction, JSON,
   code generation, identity and two-tool calling pass, but the six-problem
   reasoning suite fails 0/6 with thinking on and the model is weak on exact
   arithmetic; do not rely on it for multi-step quantitative reasoning without
   external tools.
4. **Tool/text use is viable:** recommended sampling (temp 1.0, top_p 0.95,
   top_k 20, min_p 0, presence_penalty 1.5) gives coherent short answers and
   correct tool calls; think off for quick answers, low/medium/xhigh
   deliberately for harder prompts (card default xhigh).
5. **OpenCode:** `llamacpp-loyal/loyal-6gb` is configured and validated; run
   `.\loyal.ps1 start -Run`, then `opencode` and select it (or
   `.\loyal.ps1 ask "..." [-Variant low|medium|xhigh|nothink]`), and stop with
   `.\loyal.ps1 stop`.

## 14. Artifact index

All under `results/loyal-2026-12/`:

- `llamacpp/gguf-metadata.json` — full selected GGUF metadata + tensor types + SHA-256.
- `llamacpp/provenance-20261221.json` — model/engine/build/machine provenance.
- `llamacpp/upstream-model-card-20261221.md` — model card snapshot.
- `llamacpp/runtime-llama-cpp-base-commit.txt`, `model-SHA256SUMS.txt` — upstream files.
- `llamacpp/build-llama-no-ssl-excerpt.txt` — final build evidence excerpt.
- `llamacpp/launch-loyal-ctx262144.json`, `launch-loyal-ctx262144-q8kv.json` — exact argv/configs.
- `llamacpp/status-ctx262144-q8kv-after-start.txt`, `status-ctx262144-q8kv-after-sweep.txt`, `status-final-idle.txt`, `launcher-start-ctx262144-q8kv.txt`, `launcher-stop-ctx262144-q8kv.txt` — status/launcher smoke snapshots.
- `llamacpp/props-loyal-ctx262144*.json`, `models-loyal-ctx262144*.json` — `/props` and `/v1/models`.
- `llamacpp/server-stderr-loyal-ctx262144*.txt`, `server-stderr-loyal-ctx262144-q8kv.txt`,
  `server-stderr-loyal-ctx262144-f16-with-requests.txt` — engine logs.
- `llamacpp/cross-engine-eval-llamacpp-20261221-124532.json`, `cross-engine-eval-console.txt` — gate + baseline decode.
- `llamacpp/probes-llamacpp-20261221-124637.json`, `probes-console.txt` — probes.
- `llamacpp/six-problem-low-max8192.json`, `six-problem-variants.json` — extended quality controls.
- `llamacpp/context-sweep/context-sweep-20261221-125540.json`, `.md`, `context-sweep-console.txt` — sweep.
- `llamacpp/resources-ctx262k-q8kv-sweep.csv`, `resources-ctx262k-q8kv-sweep-summary.json` — sampler.
- `llamacpp/metrics-ctx262144-q8kv-before-eval.txt`, `metrics-ctx262144-q8kv-after-sweep.txt` — Prometheus snapshots.
- `llamacpp/machine-state-20261221-preload.txt`, `machine-state-20261221-end.txt` — machine state.
- `llamacpp/quality-followups-20261221.json`, `five-problem-low-max5120.json` — five-problem/tool-xhigh follow-ups.
- `llamacpp/verbose-load-ctx262144-q8kv.txt`, `launch-loyal-verbose-load-ctx262144-q8kv.json` — verbose load/placement evidence.
- `llamacpp/ctx32768-f16-smoke.json`, `launch-loyal-ctx32768-f16.json`, `props-loyal-ctx32768-f16.json`, `server-stderr-loyal-ctx32768-f16.txt` — 32K f16 diagnostic.
- `opencode-smoke/opencode-debug-config.txt`, `opencode-models-before-live.txt`,
  `opencode-loyal-provider-snippet.jsonc`, `live-smoke-summary.json`, `live-base-xhigh.txt`,
  `live-nothink.txt`, `live-low.txt`, `live-launcher-medium.txt`,
  `live-launcher-nothink-clean.txt`, `live-launcher-nothink-meta.txt` — live smoke logs.
