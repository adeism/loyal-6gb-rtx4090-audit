# Loyal 6GB - local RTX 4090 measurements vs upstream model card

Local measurements were made on 2026-12-21 on the reference RTX 4090 24 GB,
128 GB DDR5 (currently 4000 MT/s), i9-13900K, Windows 11 Pro Education
10.0.26300, driver 616.92, display on the RTX 4090. Engine: `llama.cpp`
commit `1f1e6cb` + upstream `explicit-post` patch, built locally (CUDA 12.9,
MSVC 19.44, Release). Server: 262,144 context, `q8_0` K/V unless noted,
flash-attn on, ngl 99, recommended sampling (temp 1.0, top_p 0.95, top_k 20,
min_p 0, presence_penalty 1.5, seed 42), reasoning effort `low` unless noted.
Raw evidence: `results/loyal-2026-12/llamacpp/`.

| Dimension | Local measured (this audit) | Upstream model card / notes |
|---|---|---|
| Model / license | `LoyalAI/loyal-6gb` revision `5a1e0aad…`; 6,163,839,520 bytes; SHA-256 matches `fd6c4ab8…ec079`; Apache-2.0; base `Qwen/Qwen3.8-27B`; 26.90B params | Same; card says first checkpoint, still training; single 6.16 GB GGUF, 8.7× smaller than 16-bit 53.8 GB |
| Quant / tensors | 400 TQ1_0, 96 F16, 353 F32, 1 Q3_K, 1 Q2_K (851 tensors); ftype `TQ1_0 - 1.69 bpw ternary`; `/v1/models` size 6,152,718,336 bytes | Ternary decoder 5.13 GB, Q3_K output head 0.55 GB, Q2_K embeddings 0.42 GB; 262K context; Qwen3.8-27B architecture |
| Engine requirement | Base `1f1e6cb` + upstream `llama-cpp-explicit-post.patch` (`ca5c760c…39b6`); builds cleanly; version `1.1.0-dev (build 1, commit 1f1e6cb)` | Card says build llama.cpp at `runtime/llama-cpp-base-commit.txt` commit with the `explicit-post` patch (rotated ternary basis) |
| Load / ready | **6.16 s** with q8_0 KV; **6.18 s** with card-exact f16 KV; `/health`+`/v1/models`+VRAM≥5,000 MiB | Card says weights take 6.16 GB; lower `--ctx-size` if KV does not fit |
| VRAM at 262,144 ctx | f16 KV: **23,796 used / 343 free MiB**; q8_0 KV: **17,461 used / 6,678 free MiB** (fresh launcher start); f16 tiny requests raised used to 23,871 MiB (268 free) | Card default command uses default f16 KV; 24 GB card; no explicit VRAM headroom claim |
| Prompt prefill / TTFT | f16 262K: **0.64–0.97 tok/s** on 17–26-token prompts (26.57–26.92 s TTFT), pathological. q8_0 262K: 41.86 tok/s (26 tok), 157.27 tok/s (78 tok) warm probes; 172–176 tok/s on 87–88-token eval decode prompts; sweep cold prefill 4K 1,343.7, 32K 1,528.7, 64K 1,437.0, 128K 1,233.6, 262K 981.7 tok/s. Diagnostic 32K f16: 590.6 ms / 54 tok (91.44 tok/s) | Card does not publish local-hardware throughput; vendor/upstream benchmarks are separate |
| Decode throughput | **66.75–67.22 tok/s** (mean **66.96**, n=3×1,024 tokens, unique nonces, `cache_prompt=false`, reasoning low); short 128-token probe 65.30 tok/s | Card does not publish tokens/s; measured 3-run gate |
| Filled-context decode | Sweep q8_0: 4K **67.00**, 32K **50.45**, 64K **38.73**, 128K **26.05**, 262K **16.19** tok/s (256-token probes); 32K f16 short-prompt diagnostic 128-token decode 61.79 tok/s | Card does not publish filled-context decode |
| Correctness gate | **5/5 PASS**: identity `I am Qwen, a large language model developed by Alibaba Group.`, 17×23=391, strict 3-city JSON valid, `is_prime` 6/6 local, baseline decode completed | Base Qwen3.8-27B identity is expected for a Qwen-base checkpoint; card promotes tool/instruction benchmarks |
| Tool calling | **2/2** at reasoning low (146 completion tokens, 2.812 s) and **2/2** at xhigh (245 completion tokens, 4.510 s): get_weather Tokyo/celsius + read_file README.md, presence 1.5 | Card recommends presence penalty 1.5 for tools/conversations; BFCL v3 76.2 / BFCL v4 75.0 claims not reproduced |
| Thinking on/off | Default template (`xhigh` + thinking on) answered 391 (49 tokens, 1.25 s); thinking off 391 (4 tokens, 0.36 s); six-problem reasoning arms failed 0/6 (truncated at 4096; low also truncated at 8192); thinking-off JSON 1/6; E-only wrong `63` vs actual 115 | Card says thinking on by default, `enable_thinking=false` to disable, supported reasoning_effort low/medium/xhigh matching server caps; upstream benchmarks not math |
| Context sweep / long context | Core 5-tier sweep 4K/32K/64K/128K/256K: **5/5 OK, 3/3 needle depths pass each**; actual prompts 2,050 (4K reserve-capped 50.05%) / 30,133 (91.96%) / 60,081 (91.68%) / 119,898 (91.47%) / 240,227 (91.64%); sweep peak VRAM 17,712 used / 6,427 free MiB; total 670.11 s; see `README.md` + raw sweep JSON | Card states 262,144 context; upstream does not publish needle results |
| Vision | Not supported: `/props` modalities vision/video/audio all false; text-only GGUF | Card lists text-generation + tool use + reasoning; no vision claim |
| Upstream benchmark table | **Not reproduced** (different harnesses/tasks) | Card: IFEval 91.8, IFBench 75.9, τ²-bench 82.4, BFCL v3 76.2, BFCL v4 75.0, τ³-bench 84.2 (vs Qwen 3.8 27B / Bonsai 2.5 27B columns) |
| Slots / concurrency | Card command yields `n_slots=4, n_ctx_slot=262144, kv_unified=true`; audit sent sequential requests only; no concurrent throughput tested | Card command omits `--parallel` |
| Other engines | Not tested (Strata/Basalt/vLLM/Unsloth) | Card quick start targets llama.cpp patched build |

**Context-f16 diagnostic:** 32K f16 loaded 6.19 s at 9,470 / 14,669 MiB VRAM, 54-token prompt 590.6 ms, 128-token decode 61.79 tok/s; not a controlled comparison.

**Caveats:** local numbers are single-machine, single-session observations with
f16 and q8_0 KV measured at different times (not a controlled A/B); the f16
262K slowdown was not profiled; the six-problem suite is the audit's own
custom test, not an upstream benchmark; upstream card benchmarks use different
harnesses and are left as claims. No local value was adjusted to match the card.
