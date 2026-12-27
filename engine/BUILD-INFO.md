# Where the files in `engine/` come from

`ling33-engine.tar.gz` holds three prebuilt programs, compiled from committed source in a container with every tool pinned.

| | |
|---|---|
| Source | Blackwellboy's private fork `oceans12-janght`, commit `a556d6959e79f61520fde5e53fc6a0e6eda0c767` |
| Forked from | [jjang-ai/janght-cuda](https://github.com/jjang-ai/janght-cuda), Eric's main at `b8281cf` |
| Built for | DGX Spark only: Linux aarch64, GPU code for `sm_121a` |
| Compilers | CUDA 13.0 (nvcc 13.0.88), GCC 13.3.0 |
| Weights | `dealignai/Ling-3.3-flash-UNCENSORED-JANGT1.5` at `007b43c0f9ce6440ad622a32c25a2dc370a6586b` (not in the archive) |
| Drafter | `inclusionAI/Ling-3.3-flash-dspark` at `75169994ab632375fed7c84011b090390ab04abc` (not in the archive) |

**You can't rebuild these files yourself today**, because our fork is private. The checksums let you check that you have the files we tested.

| File | What it is | SHA-256 |
|---|---|---|
| `ling33_serve` | the engine and API server | `744ba4002286dca04730336a47bc657165b5e16ef7bc54980b0930582b4b2237` |
| `ling33_pack` | turns the download into one file for the engine | `29d9153d2aefab93c9355bc01c509daa52b4b6d8c8205feacc6f81db0d2a72c0` |
| `ling33_worker` | second-Spark helper, not used on one Spark | `00e76d51cd0d2aca647fd865679281e964813e7cbd9233908ad223bfb131d220` |

The finished weight file that the installer makes, `rank0.ling33`, should be 109,323,145,216 bytes with SHA-256
`17905a1ecdd620e3c81650a146c7640a26bede141c115780a6a3461ec6087977`. The installer checks the size.

## What we changed in Eric's engine

Each step below was written for the DGX Spark. Eric's main already has many of our earlier Ling fixes.

- Attention and dense parts can be stored at 4 bits (`--q4`), and memory is read in whole 64-byte pieces, which is how a Spark hands it out.
- The expert layers use the chip's matrix units for short steps, and the shared expert runs beside the others.
- The server no longer waits 4 ms between two streamed words.
- Text can be copied from the chat up to 15 words at a time, also when sampling.
- Any GPU job that is refused stops the engine instead of giving wrong words.
