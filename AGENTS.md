# AGENTS.md — repository and workspace guide

## Purpose

This repository is the local audit of **LoyalAI/loyal-6gb** (26.90B-parameter
ternary 27B, single 6.16 GB GGUF, base model Qwen/Qwen3.8-27B) on one
**RTX 4090 24 GB** (Windows 11, driver 616.92, i9-13900K 24C/32T, 128 GB DDR5,
Intel UHD 770 present). It records measured build/load behavior, memory
headroom, correctness probes, throughput, long-context sweep results, caveats,
reproducible scripts and raw evidence. Every number in the docs was measured
on this machine on 2026-12-21 unless explicitly marked upstream; conclusions
must stay tied to logs and raw JSON.

Sibling audits on the same machine: `adeism/qwen4-35b-a3b-rtx4090-audit`,
`adeism/mistral-5-nano-nemochonk-95b-rtx4090-audit`,
`adeism/deepseek-v4.1-flash-1214-rtx4090-audit`,
`adeism/muse-glimmer-1.5-30b-rtx4090-audit`.

**Machine state for these measurements (checked 2026-12-21):** 4×32 GB Corsair
CMK64GX5M2B5200C40 running at **4000 MT/s**, display on the **RTX 4090**
(1920×1080@60; iGPU idle), idle VRAM ~1.0 GiB (1,029-1,032 MiB observed),
RAM used ~34–38 GiB before load. Do not change BIOS/display/RAM settings
yourself, and state which machine state a measurement came from.

## Language and style

- **All tracked repository content must be in English**: Markdown docs,
  reports, scripts, comments, user-facing strings, JSON keys/text, CSV headers.
  Chat replies may be in Indonesian (the user's language); keep code, docs,
  identifiers, report text and commit messages in English.
- Preserve every measured number, table, link, artifact path, and caveat.
  Use English number formatting in prose (decimal point, e.g. `66.96`,
  `23,796 MiB`). Keep reports tied to raw logs/JSON; never invent or "fix" a
  measured value.

## Model and engine paths (outside the repo)

- **Model:** `LoyalAI/loyal-6gb` revision
  `5a1e0aadca6e25468146e0ef18e1f191102de693` (HF API), file
  `D:\Github\loyal-6gb-rtx4090-audit\loyal-6gb-workspace\model\loyal-6gb.gguf`
  (6,163,839,520 bytes; SHA-256
  `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079`;
  Apache-2.0; base `Qwen/Qwen3.8-27B`). Runtime notes and patch under
  `...\model\runtime\`.
- **GGUF metadata:** architecture `qwen35`, 65 blocks, embedding 5120,
  context length 262,144, `full_attention_interval=4`, 24 heads / 4 KV heads,
  key/value length 256, SSM conv kernel 4 / state 128 / group 16 / time-step
  rank 48 / inner 6144; 851 tensors: **400 TQ1_0**, 96 F16, 353 F32, 1 Q3_K,
  1 Q2_K; `prism.hadamard` version 1, block size 1024,
  `normalized-sylvester-walsh-hadamard`, axis `input-last-dimension`,
  sign mode **`explicit-post`**, gdn_v_grouped true. Full dump:
  `results/loyal-2026-12/llamacpp/gguf-metadata.json`.
- **Required engine patch:** upstream model repo ships base commit
  `1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c` and
  `runtime/llama-cpp-explicit-post.patch` (SHA-256
  `ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6`; copy in
  `patches/llama-cpp-explicit-post.patch`). The model stores ternary weights in
  a rotated basis; without the `explicit-post` sign handling it cannot produce
  correct outputs.
- **Local build:** `loyal-6gb-workspace\llama.cpp` at base commit
  `1f1e6cb` with the patch applied (patched diff git hash
  `a1bef92bce3f0286843415cd942d5e23af78830f`), built Release with MSVC
  19.44.35216 (VS 2022 BuildTools), CUDA 12.9 (`nvcc` 12.9.86), CMake 3.28.1,
  Ninja 1.13.1, `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=89 -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DGGML_NATIVE=ON`;
  targets `llama-server`, `llama-bench`. Binary:
  `loyal-6gb-workspace\llama.cpp\build\bin\llama-server.exe`
  (`version: 1.1.0-dev (build 1, commit 1f1e6cb)`).
- **Runtime DLL requirement:** the CUDA runtime bin
  (`C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.9\bin`, provides
  `cudart64_12.dll`, `cublas64_12.dll`, `cublasLt64_12.dll`) must be on PATH or
  the executable exits `-1073741515` (DLL not found). `scripts\start_loyal.ps1`
  prepends the build bin and CUDA 12 bin automatically.
- **Never commit** the model GGUF, workspace build, root `logs/`, `*.pid`,
  binaries/DLLs, or logs from servers. Models/builds live outside tracked repo
  content and are ignored by `.gitignore`.

## Server lifecycle (llama.cpp on :18096)

- **Start (recommended, q8_0 KV at 262K):**
  `.\loyal.ps1 start -Run` (or
  `.\scripts\start_loyal.ps1 -Context 262144 -KvType q8_0 -Label loyal-6gb-ctx262144-q8kv -Run`).
  Dry run is the default without `-Run`; script refuses a busy port, waits for
  `/health` + `/v1/models` + VRAM ≥ 5,000 MiB, writes
  `logs\loyal-6gb-*.pid`, launch JSON, stdout/stderr logs.
- **Card-exact f16 KV at 262K (for reproduction, not daily):**
  `-KvType f16` (or omit `--cache-type-*` on the card command). Measured
  23,796 MiB used / 343 MiB free at ready and a pathological prefill collapse
  (see caveats); avoid for real use unless the finding is being reproduced.
- **Stop:** `.\loyal.ps1 stop` (auto-selects newest `logs\loyal-6gb-*.pid`) or
  `.\scripts\stop_loyal.ps1 -Label <label>`. Verifies the PID is
  `llama-server.exe` from the expected build dir, stops it, waits for port
  18096 to clear and VRAM toward idle. Do not stop unrelated processes.
- **Status/logs/ask:** `.\loyal.ps1 status`, `.\loyal.ps1 logs [-Lines N]`,
  `.\loyal.ps1 ask "prompt" [-Variant low|medium|xhigh|nothink]`.
- **One server on :18096 at a time.** The NemoChonk `256k-mtp` server that was
  running earlier (started externally 11:57:16, pid 28788) was stopped with its
  own launcher at 12:42 before Loyal testing; its port is now used by Loyal.
  Do not start a second engine or assume :18096 is free without checking.
- **API:** OpenAI-compatible at `http://127.0.0.1:18096/v1`, model alias
  `loyal-6gb`, no API key (local). `/props`, `/v1/models`, `/metrics`,
  `/tokenize` available.

## Measured findings and caveats (2026-12-21)

- **Card-exact default (`--ctx-size 262144`, f16 KV, flash-attn on, ngl 99):**
  loads in **6.18 s**, VRAM **23,796 used / 343 free MiB**. Tiny requests:
  17-token prompt eval **26,571 ms / 0.64 tok/s** (2 output tokens 30.85 tok/s);
  second 26-token prompt eval **26,922 ms / 0.97 tok/s** (2 output tokens
  35.80 tok/s), VRAM 23,871/268 MiB. This is effectively unusable; nearly full
  VRAM/possible WDDM spill is the suspected cause (not isolated with a profiler).
  Raw logs: `server-stderr-loyal-ctx262144-f16-with-requests.txt`.
- **Recommended measured config (`--ctx-size 262144`, `--cache-type-k/v q8_0`,
  same card flags):** loads in **6.16 s**, VRAM **17,461 used / 6,678 free MiB**
  (fresh default launcher start; `launcher-start-ctx262144-q8kv.txt`).
  Warm-up tiny prompt 26 tokens prefill 41.86 tok/s (621 ms), 78 tokens 157.27
  tok/s; decode 65.30 tok/s (128 tokens). **Full correctness gate 5/5 passed**
  (`cross-engine-eval-llamacpp-20261221-124532.json`): identity observed
  `I am Qwen, a large language model developed by Alibaba Group.`,
  17×23=391, strict 3-city JSON valid, `is_prime` 6/6 locally, decode 3×1024
  **66.75–67.22 tok/s (mean 66.96, SD ~0.23)**, walls 15.78–15.86 s. Sampling:
  temp 1.0, top_p 0.95, top_k 20, min_p 0, presence_penalty 1.5, seed 42,
  effort low; identity temp 0.
- **Probes (`loyal_probes.py`, low/medium/xhigh):** identity OK; tool calling
  **2/2** (`get_weather(Tokyo,celsius)` + `read_file(README.md)`, 146
  completion tokens, 2.812 s); default template (no chat_template_kwargs) 391,
  49 tokens, 1.25 s; thinking off 391, 4 tokens, 0.36 s. **Six-problem suite
  0/6 on all three efforts**: each hit the 4096-token cap with empty content
  while reasoning (low/medium/xhigh walls 62.19/61.73/62.02 s); low also hit
  8192 cap (125.6 s, empty content) stuck on problem E/2^100 arithmetic.
  Thinking-off produced a JSON object but only **1/6** correct (F=89; E=6495);
  standalone E-only thinking off gave `63` (actual digit sum of 2^100 is 115).
  This is a measured quality caveat of this checkpoint/quant, not a harness
  failure; upstream card benchmark claims are not reproduced.
- **Context sweep:** 12:55-13:06 +07:00, core 5-point q8_0-KV sweep
  4K/32K/64K/128K/262K, reasoning low, presence 1.5: **5/5 tier OK, 3/3
  needle depths passed on every tier**, all six expected facts returned.
  Actual prompts 2,050 (4K reserve-capped 50.05%) / 30,133 (91.96%) / 60,081
  (91.68%) / 119,898 (91.47%) / 240,227 (91.64%); cold prefill 1,343.7 /
  1,528.7 / 1,437.0 / 1,233.6 / 981.7 tok/s; filled-context decode 67.00 /
  50.45 / 38.73 / 26.05 / 16.19 tok/s; warm append 1,366.3 / 1,238.7 /
  1,085.0 / 859.5 / 626.8 tok/s (delta 898-909; 128K stopped 970 tok with
  WARM_ACK, other tiers hit the 1,024 cap in reasoning); sweep VRAM peak
  17,712 / 6,427 MiB; sampler (300 samples) peak GPU used 17,832 MiB, peak
  process WS 15,340.4 MiB, peak OS RAM used 52,770.2 MiB; total 670.11 s.
- **Verbose load (q8_0, 262K):** ready 6.17 s, 17,446 / 6,693 MiB;
  `offloaded 66/66 layers to GPU`, CPU_Mapped 397.85 MiB, CUDA0 model
  5469.84 MiB, KV 8704.00 MiB, RS 598.50 MiB, compute 1384.02 MiB,
  `loaded 400 Hadamard-folded weight(s) ... 1 rotation(s) and 3 sign vector(s)`,
  graph nodes 5498; `n_layer=64`, `n_layer_all=65`, `n_expert=0`.
- **32K f16 diagnostic:** ready 6.19 s, 9,470 / 14,669 MiB; 54-token prompt
  590.6 ms (91.44 tok/s), 128-token decode 61.79 tok/s (2.651 s), confirming
  f16 KV itself is fine at lower context; 262K f16 exhausts VRAM headroom.
- **Quality follow-ups:** tool call at xhigh **2/2** (245 completion, 4.51 s);
  five-problem (no E) low thinking hit 4096 (61.98 s) and 5120 (77.42 s) caps
  with 0/5 parsed (reasoning tail had C/D/F correct); thinking-off five-problem
  hit 1024 cap with reasoning-like content (0/5); no change to six-problem
  0/6 result.
- **Final state (13:19:50):** Loyal servers stopped via `loyal.ps1 stop` /
  `stop_loyal.ps1` (including launcher start/stop smoke); 32K f16/verbose
  servers also stopped; port 18096-18099 free; no `llama-server` process;
  idle VRAM **895 / 23,244 MiB**; RAM 37,500 MiB used / 93,264 MiB free;
  commit 52,770 MiB used. Evidence: `machine-state-20261221-end.txt`,
  `status-final-idle.txt`. Default `loyal.ps1 start -Run` smoke:
  `launcher-start-ctx262144-q8kv.txt`, ready 6.16 s, VRAM 17,461 / 6,678 MiB;
  stop exit 0 (`launcher-stop-ctx262144-q8kv.txt`).
- **Vision:** not supported (GGUF is text-only; `/props` modalities vision
  false, video false, audio false). No mmproj test.
- **`n_slots=4` default:** card command does not pass `--parallel`; server
  reports `n_slots=4, n_ctx_slot=262144, kv_unified=true`. Record this in
  reports; single-request sequential tests were used.

## OpenCode integration

- Config: `C:\Users\MSI\.config\opencode\opencode.jsonc` (JSONC with
  comments). Backup before edit:
  `opencode.jsonc.bak-before-loyal-6gb-20261221`.
- Added provider **`llamacpp-loyal`** (name `llama.cpp (patched) | LoyalAI
  Loyal 6GB (port 18096)`, baseURL `http://127.0.0.1:18096/v1`, apiKey local)
  with model **`llamacpp-loyal/loyal-6gb`**: modelID `loyal-6gb`, limit
  262144 context / 32768 output, tools true, input/output text, compatibility
  `reasoningField: reasoning_content`, base body
  `chat_template_kwargs.reasoning_effort=xhigh`, variants `low`, `medium`,
  `xhigh`, `nothink` (`enable_thinking: false`). Server itself supplies the
  recommended sampling defaults (presence 1.5, temp 1.0, top_p 0.95, top_k 20,
  min_p 0).
- Validated: `opencode debug config` exit 0; `opencode models` lists
  `llamacpp-loyal/loyal-6gb`; `opencode reload` printed `Configuration
  reloaded` (exit 0); global default model remains
  `opencode-go/deepseek-v4.1-flash` (do not change). Evidence:
  `results/loyal-2026-12/opencode-smoke/opencode-debug-config.txt`,
  `opencode-models-before-live.txt`.
- Live smoke (`results/loyal-2026-12/opencode-smoke/`, summary in
  `live-smoke-summary.json`): `llamacpp-loyal/loyal-6gb` base xhigh -> OK exit
  0 in 17.04 s; `#nothink` -> OK exit 0 13.41 s; `#low` -> OK exit 0 12.59 s;
  `loyal.ps1 ask ... -Variant medium` -> OK exit 0 5.08 s; clean redirected
  `loyal.ps1 ask ... -Variant nothink` -> OK exit 0 16.58 s. PowerShell 5.1
  NativeCommandError from OpenCode ANSI stderr was handled in `loyal.ps1`
  (ErrorActionPreference Continue around the native call, real exit code
  returned). `loyal.ps1 ask` auto-start path was not exercised (server was
  already running). Only one model on :18096; the NemoChonk provider still
  points at :18096 too, so stop/start servers when switching between
  NemoChonk and Loyal.

## Context standard and benchmark protocol

- Canonical context tiers: `32,768`, `65,536`, `131,072`, `262,144`
  (plus `4,096` lower anchor in this audit's core sweep ladder); model
  documents 262,144 context and 262,144 n_ctx_train. Use 262,144 when it fits
  with headroom; record configured vs actual prompt tokens. Record deviations
  (e.g. q8_0 KV workaround at 262K) explicitly and never silently downgrade.
- One variable at a time, same prompt builder/sampling across comparisons;
  label cross-config numbers as not controlled A/B (especially f16 vs q8_0 KV).
- Throughput cells: unique 12-hex nonce, `cache_prompt:false`, record
  prompt/completion tokens and `finish_reason`; 3×1024 decode baseline and
  256-token filled-context decay probe in sweep. No `ignore_eos` beyond normal
  max_tokens caps; record truncation. Presence penalty 1.5 per card; do not
  change measured values.
- Readiness: `/health` 200 + `/v1/models` id + VRAM threshold; verify
  `/props` n_ctx = 262144, chat_template_caps reasoning_effort levels
  low/medium/xhigh (minimal/high/max rejected), tools true, modalities
  text-only. Check engine/model logs after every run; record errors and
  failures verbatim.
- Noise rule: differences < 5% are noise; single-run rows are indicative.
- Resources: record `nvidia-smi` used/free before/after; sampler CSV/summary
  for sweep; RAM total/free via OS counters; no fabricated numbers.
- Failure honesty: OOM/crash/timeout/truncation recorded as FAIL/truncated
  with error text and last VRAM/RAM.

## Scripts / artifact conventions

- `scripts/gguf_metadata.py` — stdlib GGUF parser/hash; writes metadata and
  tensor-type summary.
- `scripts/run_cross_engine_eval.py` — shared correctness gate + 3×1024 decode
  (adapted for Loyal defaults: presence_penalty 1.5, top_p 0.95, top_k 20,
  min_p 0, efforts low/medium/xhigh, output `results/loyal-2026-12/<engine>/`).
- `scripts/loyal_probes.py` — identity, six-problem at low/medium/xhigh, tool
  calling, default-template and thinking-off probes (stdlib only).
- `scripts/run_context_sweep.py` — calibrated 90–95% fill 5-tier sweep with
  3-depth multi-needle facts, filled-context decode and warm append; raw JSON
  + Markdown under `results/loyal-2026-12/llamacpp/context-sweep/`.
- `scripts/start_loyal.ps1`, `scripts/stop_loyal.ps1`,
  `scripts/sample-resources.ps1`; one-file `loyal.ps1` at repo root
  (menu/start/stop/status/logs/ask).
- Reports: `README.md`, `docs/full-audit.md`, `docs/engines/llama-cpp.md`,
  `docs/engines/comparison-matrix.md`, `patches/README.md`.
- Raw evidence lives under `results/loyal-2026-12/llamacpp/` (including
  launch configs, stderr logs, props/models, probes, eval, sweep, sampler) and
  `results/loyal-2026-12/opencode-smoke/`. `logs/` is ignored runtime state.
- Never overwrite existing timestamped artifacts; add new timestamped files.

## Pre-commit checks

1. Parse every `results/**/*.json` and CSV.
2. Parse every modified `.ps1` with PowerShell's parser
   (`[System.Management.Automation.Language.Parser]::ParseFile(...)`).
3. `python -m py_compile` modified Python scripts.
4. Scan tracked `.md`, `.ps1`, `.py`, `.json`, `.csv`, `.txt` for residual
   Indonesian words; all tracked content must be English.
5. `git diff --check` and `git diff --cached --check`; confirm no model,
   workspace, `logs/`, `*.pid`, `*.exe`/`*.dll` or gitignored artifacts staged.
6. Confirm `git status` shows only intended changes; commit on `main` and push
   to `origin main`; verify pushed hash with `git ls-remote`.

## Git

- Branch `main`; remote `origin`
  (`https://github.com/adeism/loyal-6gb-rtx4090-audit.git`).
- **Always use GitHub account `adeism`** for this repo. Repo-local credential
  helper `.git/gh-adeism-credential.ps1` wired through repo-local
  `credential.https://github.com.helper` requests a token with
  `gh auth token --hostname github.com --user adeism`. Do not switch the
  global active account.
- Commit messages in English, concise and descriptive. Do not force-push or
  rewrite published history.
- Do not restart/stop unrelated user processes or modify VRAM/system/BIOS
  settings outside the requested task.

## Working efficiently in future conversations

- Start by reading this file, `README.md`, relevant raw JSON, checking
  `git status --short`, port 18096 and `nvidia-smi`, instead of rediscovering
  the stack. Use `.\loyal.ps1 status` to see the active Loyal server.
- Prefer new timestamped results over overwriting old artifacts; keep existing
  evidence intact.
- Do not leave hidden state: record launch config/label/PID/port, logs, and
  whether a server remains running in the final reply. If a server is left
  running, say so explicitly.
- Chat in Indonesian if the user writes Indonesian; write repository artifacts
  in English.
