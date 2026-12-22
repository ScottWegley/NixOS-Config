# Model Info

This file contains the base URL, model ID, and context size for all models configured for Basalt and Magnitude in this NixOS configuration.

## Basalt

Basalt serves an OpenAI-/Anthropic-compatible API on `http://127.0.0.1:8003/v1`. Models are defined in `home-manager/basalt.nix` and compiled in `pkgs/basalt.nix`. The API model ID is the alias set in the router config. With the v2 router enabled, models are loaded on-demand with `max-loaded-models: 1` and `lazy: true`. The router config is at `~/.local/state/basalt/basalt_config.json`.

Base URL: `http://127.0.0.1:8003/v1`

| Base URL | API Model ID | Model Name | Pack File | Max Context | Configured Context | KV |
|----------|--------------|------------|-----------|-------------|--------------------|----|
| http://127.0.0.1:8003/v1 | inkling2 | Inkling 2 Mini — images, no video | Inkling-2-Mini-NVFP4-MX8.basalt | 1,048,576 | 1,048,576 | fp8 |
| http://127.0.0.1:8003/v1 | qwen4 | Qwen4-35B-A3B — images and video | Qwen4-35B-A3B-NVFP4.basalt | 1,048,576 | 1,048,576 | int8 |
| http://127.0.0.1:8003/v1 | museglimmer | Muse Glimmer 1.5 — dense; images and video | Muse-Glimmer-1.5-30B-NVFP4.basalt | 1,048,576 | 1,048,576 | int8 |
| http://127.0.0.1:8003/v1 | flashnext | Qwen3.8-Flash-Next — images and video | Qwen3.8-FN-NVFP4-DQ6_K.basalt | 262,144 | 262,144 | int8 |
| http://127.0.0.1:8003/v1 | deepseek | DeepSeek-V4.1-Flash — images, no video | DeepSeek-V4.1-Flash-1017-UD-IQ1_M.basalt | 1,048,576 | 1,048,576 | fp8 |
| http://127.0.0.1:8003/v1 | mistral5 | Mistral 5 Nano Preview — text and images, MTP drafter | Mistral-5-Nano-Preview-MXFP4.basalt | 1,048,576 | 1,048,576 | fp8 |

*All context sizes are the recommended value from the Basalt models table and can be overridden via `BASALT_MAX_CONTEXT`.*

### Cline VS Code Extension configuration

Cline uses OpenAI-compatible endpoints. For Basalt:

* **API Base URL**: `http://127.0.0.1:8003/v1`
* **API Key**: Basalt does not require authentication. Use any non-empty string, e.g. `no-key` or leave blank if Cline allows.
* **Model ID**: Use the alias from the table above, e.g. `mistral5`, `inkling2`, `qwen4`, `museglimmer`, `flashnext`, `deepseek`.

In Cline settings, set:
```
OpenAI API Base URL: http://127.0.0.1:8003/v1
OpenAI API Key: no-key
Model: mistral5
```

With the router enabled, you can switch models by changing the Model ID in Cline without restarting Basalt. The router will swap the loaded engine on first request. Max context is configured per model in `~/.local/state/basalt/basalt_config.json`. You can raise or lower `max-context` there and reload the service, or override temporarily with `BASALT_MAX_CONTEXT` in `~/.config/basalt/env`.

## Magnitude

Magnitude runs as a Docker container `magnitudedev/magnitude` on port 10100. It serves an OpenAI-/Anthropic-compatible API at `http://localhost:10100/inference/v1`. Models are pulled on-demand via `docker exec magnitude magnitude models pull "<MODEL_ID>"`.

Base URL: `http://localhost:10100/inference/v1`

The table below lists the models recommended by Magnitude at `magnitude.dev/models` with their published context sizes. Model IDs are the human-readable names used by the Magnitude CLI and API.

| Base URL | Model ID | Model Name | Context Size |
|----------|----------|------------|--------------|
| http://localhost:10100/inference/v1 | DeepSeek V4.1 Flash | DeepSeek V4.1 Flash Multimodal MoE | 1M |
| http://localhost:10100/inference/v1 | Mistral 5 Flash | Mistral 5 Flash Frontier multimodal hybrid MoE | 1M |
| http://localhost:10100/inference/v1 | Inkling 2 Small | Inkling 2 Small Large multimodal MoE | 1M |
| http://localhost:10100/inference/v1 | Mistral 5 Nano | Mistral 5 Nano Multimodal hybrid MoE | 1M |
| http://localhost:10100/inference/v1 | Muse Glimmer 1.5 | Muse Glimmer 1.5 30B Dense multimodal | 1M |
| http://localhost:10100/inference/v1 | Qwen3.8 Flash Next | Qwen3.8 Flash Next Large multimodal MoE | 256K |
| http://localhost:10100/inference/v1 | GLM-5.3 Flash | GLM-5.3 Flash Multimodal MoE | 1M |
| http://localhost:10100/inference/v1 | Inkling 2 Mini | Inkling 2 Mini Compact multimodal MoE | 1M |
| http://localhost:10100/inference/v1 | Qwen3.8 27B | Qwen3.8 27B Large dense multimodal | 256K |
| http://localhost:10100/inference/v1 | Qwen4 35B-A3B | Qwen4 35B-A3B Multimodal MoE | 1M |
| http://localhost:10100/inference/v1 | Nemotron 3.5 Super VL 120B-A12B | Nemotron 3.5 Super VL 120B-A12B Workstation-class hybrid MoE | 1M |
| http://localhost:10100/inference/v1 | Nemotron 3.5 Bolt 74B-A9B | Nemotron 3.5 Bolt 74B-A9B Compressed hybrid MoE | 256K |
| http://localhost:10100/inference/v1 | Qwen3.6 35B-A3B | Qwen3.6 35B-A3B Efficient MoE coding | 256K |
| http://localhost:10100/inference/v1 | Gemma 4 12B | Gemma 4 12B Mid-size dense | 256K |
| http://localhost:10100/inference/v1 | Qwen3.5 4B | Qwen3.5 4B Compact dense | 256K |
| http://localhost:10100/inference/v1 | Liquid LFM3 1.7B | Liquid LFM3 1.7B Compact hybrid Liquid | 256K |
| http://localhost:10100/inference/v1 | Nemotron 3.5 Bolt E4B | Nemotron 3.5 Bolt E4B Compact dense | 64K |

*Magnitude supports any GGUF model from supported families. The above are the currently recommended models with published context limits. Context sizes are as published on magnitude.dev/models.*
