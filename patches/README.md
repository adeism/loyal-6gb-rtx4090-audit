# Patches and engine provenance

Loyal 6GB stores its ternary decoder weights in a rotated basis, so the model
card requires a `llama.cpp` build that applies the matching transform at load
time. The upstream model repository ships the base commit and patch under
`runtime/`; both are recorded here for reproducibility.

| Item | Source / revision | Local status | Notes |
|---|---|---|---|
| Model weights | [`LoyalAI/loyal-6gb`](https://huggingface.co/LoyalAI/loyal-6gb), revision `5a1e0aadca6e25468146e0ef18e1f191102de693` | Downloaded unmodified | `loyal-6gb.gguf`, 6,163,839,520 bytes, SHA-256 `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079`; Apache-2.0; base model `Qwen/Qwen3.8-27B`. |
| Model runtime notes | `runtime/llama-cpp-base-commit.txt` (`1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c`) and `runtime/llama-cpp-explicit-post.patch` from the model repo | Downloaded with the model | Base commit: `unicode : fix \p{Lu} and \p{Ll} (#33403)`, 2026-11-30. |
| Local patch copy | [`llama-cpp-explicit-post.patch`](llama-cpp-explicit-post.patch) | Exact upstream copy | SHA-256 `ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6`; applies cleanly to base commit `1f1e6cb` with `git apply`. |
| Engine | `ggml-org/llama.cpp` commit `1f1e6cb` + upstream `explicit-post` patch | Built locally on 2026-12-21 | Release build, MSVC 19.44.35216 (VS 2022 BuildTools), CUDA 12.9 (`nvcc` 12.9.86), `GGML_CUDA=ON`, `CMAKE_CUDA_ARCHITECTURES=89`, Ninja; targets `llama-server`, `llama-bench`. |
| Patch contents | `conversion/base.py`, `ggml/src/ggml-cuda/{convert.cu,convert.cuh,ggml-cuda.cu,mmvq.cu}`, `src/llama-{context,graph,model}.cpp`, `src/llama-model.h` | Applied unmodified | Adds TQ1_0 CUDA support/MMQ exclusion and `prism.hadamard.sign_mode=explicit-post` handling (`signs_after`). |
| Other engines | Strata, Basalt, vLLM, Unsloth | Not tested | Only upstream llama.cpp with the required runtime patch is in scope for this audit. |

Do not add local patches here without a reproducible diff, provenance and a
dedicated measurement note; keep third-party binaries and model weights
outside the repository.
