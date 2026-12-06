# Community benchmark on NVIDIA GeForce RTX 5070

Measured on 2026-12-06 with `tools/strata_bench.py` (suite 1, 3 runs per test, medians with ranges). Speeds are the engine's own timings; first-token times are measured by the client over HTTP. Speed only: no correctness check was run.

## Hardware and software

- GPU and VRAM: NVIDIA GeForce RTX 5070, 12 GiB VRAM
- CPU: AMD Ryzen 7 7800X3D 8-Core Processor (8 cores, 16 threads); installed RAM: 31.1 GiB; storage: Samsung SSD 980 PRO 1TB SSD/NVMe; Samsung SSD 990 EVO Plus 1TB SSD/NVMe
- OS: Windows 11 (10.0.26300); GPU driver: 621.47; CUDA (driver supports up to): 13.5
- Strata: project ?, commit not a git checkout; engine 0.1.75.1
- GPU detail (after the run, near idle): power_limit_w=250.00, power_draw_w=188.33, pcie=gen4 x16, pstate=P1, temp_c=62.39
- Background workloads: not recorded (GPU power limit/draw read above)

## Model and configuration

- Model and quantization: qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local
- Context: 131072 tokens; parallel slots: 1
- Settings: the install's own configuration, unchanged; thinking off for the suite; temperature 0

```text
component:strata-q4-lite --pack qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local --native trunk40-UD-IQ4_XS.gguf --native-dense-gguf trunk40-UD-IQ4_XS.gguf --ple-gguf Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf --expert-profile expert-profile-40x256.bin --expert-cache auto --prefill 4096 --vram-reserve-mib 512 --kv int8 --vision --spec 2 --max-context 131072 --kv-resident 16384
```

## Method

Run by `python tools/strata_bench.py --long` against the HTTP API of a Strata server (already running); model loading is not timed. One warm-up chat and a 1K prompt are discarded first. Every prompt starts with a unique tag, so the conversation cache cannot help the fresh-prompt tests.

- short chat: the three questions of `tools/ab_engine.py`, up to 100 new tokens, 3 runs
- 4K / 16K prompts: generated word lists sized by a calibration request, 24 new tokens, 3 fresh prompts each
- agent session: system prompt and four tools, then 5 turns that each add about 1500 words of a project file and continue from the model's own earlier answers (the way agent clients resend a conversation), 64 new tokens per turn, 3 sessions; the cache numbers come from the answer's usage (`cached_tokens`) and timings (`prompt_n`)
- concurrency (when run): N requests sent at the same moment, total tokens over the wall time of the burst, latency over all requests

## Results

| Configuration | Actual prompt tokens | Reused tokens | Generated tokens | Runs | Prompt tok/s median and range | Decode tok/s median and range | TTFT seconds median and range |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- |
| short chat | 57 (54-62) | 0 | 100 (100-100) | 9 | not measured | 121.6 (115.4-126.1) | 0.20 (0.20-0.21) |
| 4K prompt, fresh | 4020 (4020-4020) | 0 (0-0) | 24 cap | 3 | 4428.3 (4249.0-4446.9) | not measured | 0.92 (0.92-0.96) |
| 16K prompt, fresh | 16058 (16058-16058) | 0 (0-0) | 24 cap | 3 | 4717.4 (4637.6-4738.0) | not measured | 3.43 (3.41-3.49) |
| 32K prompt, fresh | 32049 (32049-32049) | 0 (0-0) | 24 cap | 3 | 4653.3 (4649.4-4677.3) | not measured | 6.92 (6.89-6.93) |
| agent session, follow-up turns | 9013 (9013-9015) at the last turn | see below | up to 64 | 3 | see below | 316.7 (114.7-329.6) | 0.56 (0.48-0.61) |

Ranges are the lowest and highest of the runs; `Runs` counts requests that returned a token.

### Agent session (conversation cache)

Cache hit over the follow-up turns: 70.7 % (70.7-70.7); earlier-turn tokens read again per session: 5 (5-5) (earlier turns that the cache did not hold; the 8199 (8199-8199) new tokens of the files are read once); first turn (nothing cached) first token: 0.35 s (0.35-0.40). Corpus: `generated` (f7c53f0820e5) [generated/part0.txt, generated/part1.txt, generated/part2.txt, generated/part3.txt, generated/part4.txt].

| Turn (run 1) | Prompt tokens | Reused | Read | Prompt tok/s | First token (s) | Decode tok/s |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 546 | 0 | 546 | 1469.3 | 0.397 | 119.3 |
| 1 | 2197 | 557 | 1640 | 3454.1 | 0.488 | 114.7 |
| 2 | 3901 | 2260 | 1641 | 3112.7 | 0.544 | 293.3 |
| 3 | 5605 | 3964 | 1641 | 3016.5 | 0.561 | 314.8 |
| 4 | 7309 | 5668 | 1641 | 2950.9 | 0.573 | 316.7 |
| 5 | 9013 | 7372 | 1641 | 2909.6 | 0.583 | 324.2 |

Per-request data: `results.json`. Engine log lines from the start: `engine-log-excerpt.txt` (when this run started the server).

## Correctness and limitations

Not measured: this is a speed suite. The conversation uses the model's own replies, so token counts differ a little between runs. Machine details come from the server, `nvidia-smi`/`rocm-smi` and the OS; background load is not recorded. Total time of the suite: 64 s.
