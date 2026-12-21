---
license: apache-2.0
base_model: Qwen/Qwen3.8-27B
library_name: gguf
pipeline_tag: text-generation
tags:
  - gguf
  - loyal
  - ternary
  - conversational
  - tool-use
  - reasoning
---

<div align="center">

# Loyal 6GB

by [Loyal AI](https://loyal.ai/) · [Model Overview](https://loyal.ai/6gb)

### A 27B ternary model for local AI and personal assistants. A 6.16 GB download.

**26.90B parameters · 262K context · Ternary weights · Thinking and tool calls · First checkpoint**

[Download](https://huggingface.co/LoyalAI/loyal-6gb/resolve/main/loyal-6gb.gguf) · [Benchmarks](#benchmarks) · [Quick start](#quick-start)

</div>

Loyal 6GB is a 27B ternary model built for local AI: a personal assistant that runs on your own computer. Almost
every weight is stored as -1, 0 or +1, so the whole model, tokenizer and chat template included, is one 6.16 GB
GGUF, 8.7 times smaller than the same model at 16 bits (53.8 GB). That is small enough to run on a laptop next to
your other apps, so what you ask it stays on your machine.

We built it for the work an assistant does: following your instructions, calling the right tools and seeing a job
through. It keeps the full 262K context window, thinks before it answers, and calls tools in the same format as
Loyal.

This is the first checkpoint of Loyal 6GB. We are still training it.

## Benchmarks

Next to Bonsai 2.5 27B, another ternary 27B, and to Qwen 3.8 27B at full 16-bit size, the model both are built on:

| Capability | Benchmark | Qwen 3.8 27B | Bonsai 2.5 27B | Loyal 6GB |
|---|---|---:|---:|---:|
| Instruction following | IFEval | 91.3 | 90.8 | **91.8** |
| Instruction following (new rules) | IFBench | 71.0 | 71.0 | **75.9** |
| Solving user problems | [τ²-bench](https://github.com/sierra-research/tau2-bench/tree/v0.2.0) | 80.6 | 82.0 | **82.4** |
| Tool calling | BFCL v3 | 71.2 | 72.6 | **76.2** |
| Tools and memory | BFCL v4 | 70.8 | 67.2 | **75.0** |
| Completing tasks | [τ³-bench](https://github.com/sierra-research/tau2-bench/tree/v1.0.1) | 72.8 | 73.9 | **84.2** |

Tool calling in more detail (BFCL v4):

| Test | Loyal 6GB |
|---|---:|
| Non-live AST | **84.4** |
| Live | **78.2** |
| Irrelevance detection | **77.9** |
| Multi-turn | **53.0** |
| Memory | **69.3** |

## Quick start

The file stores its ternary weights in a rotated basis, so it needs a llama.cpp build that applies the matching
transform at load time. Build llama.cpp at the commit in `runtime/llama-cpp-base-commit.txt` with the patch in
`runtime/llama-cpp-explicit-post.patch`:

```bash
hf download LoyalAI/loyal-6gb --local-dir loyal-6gb
```

```bash
git clone https://github.com/ggml-org/llama.cpp && cd llama.cpp
git checkout $(cat ../loyal-6gb/runtime/llama-cpp-base-commit.txt)
git apply ../loyal-6gb/runtime/llama-cpp-explicit-post.patch
cmake -B build -DGGML_CUDA=ON && cmake --build build -j --target llama-server
```

### Recommended sampling settings

For conversations with tool calls, start with a **presence penalty of 1.5**. We used this setting for the
τ²-bench run with the ternary weights expanded to BF16. Keep temperature at 1.0, top-p at 0.95, top-k at 20
and min-p at 0.

A presence penalty discourages the model from repeating tokens it has already used. If the model starts
changing names, IDs or code that it needs to repeat exactly, lower the penalty toward 0. Set it to 0 to
turn it off.

The command below sets the server default. You can override it for a single request with `presence_penalty`.

```bash
./build/bin/llama-server \
  --model ../loyal-6gb/loyal-6gb.gguf \
  --alias loyal \
  --ctx-size 262144 \
  --gpu-layers 99 \
  --flash-attn on \
  --jinja \
  --reasoning-format deepseek \
  --temp 1.0 \
  --top-p 0.95 \
  --top-k 20 \
  --min-p 0 \
  --presence-penalty 1.5 \
  --host 127.0.0.1 \
  --port 8080
```

Open `http://127.0.0.1:8080` to chat, or call the OpenAI-compatible API at `http://127.0.0.1:8080/v1`. Drop
`-DGGML_CUDA=ON` for a CPU build and use `--gpu-layers 0`. Lower `--ctx-size` if the KV cache does not fit; the
weights take 6.16 GB on their own.

<details>
<summary><strong>API example with a tool</strong></summary>

```bash
curl http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "loyal",
    "presence_penalty": 1.5,
    "messages": [{"role": "user", "content": "What is the weather in Lisbon right now?"}],
    "tools": [{
      "type": "function",
      "function": {
        "name": "get_weather",
        "description": "Current temperature in a city",
        "parameters": {
          "type": "object",
          "properties": {"city": {"type": "string"}},
          "required": ["city"]
        }
      }
    }]
  }'
```

</details>

Thinking is on by default. To answer without it, send `"chat_template_kwargs": {"enable_thinking": false}`.

## The file

| | |
|---|---|
| File | `loyal-6gb.gguf`, 6,163,839,520 bytes |
| SHA-256 | `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079` (also in `SHA256SUMS`) |
| Decoder weights | ternary (TQ1_0), 5.13 GB |
| Output head | Q3_K, 0.55 GB |
| Token embeddings | Q2_K, 0.42 GB |
| Context | 262,144 tokens |
| Architecture | Qwen3.8-27B (hybrid linear and full attention) |

## License

Loyal 6GB is licensed under the [Apache License 2.0](https://huggingface.co/LoyalAI/loyal-6gb/blob/main/LICENSE).
It is built on **Qwen3.8-27B** by the Qwen team, also under Apache 2.0.

