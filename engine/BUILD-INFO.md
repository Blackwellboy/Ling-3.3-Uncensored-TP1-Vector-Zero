# Where the files in `engine/` come from

`ling33-engine.tar.gz` holds four prebuilt programs, compiled from committed source in a container with every tool pinned.

| | |
|---|---|
| Source | Blackwellboy's private fork `oceans12-janght`, commit `e8ac3a850ee5a29b6041d4178dce7871d727028c` |
| Forked from | [jjang-ai/janght-cuda](https://github.com/jjang-ai/janght-cuda), Eric's main at `b8281cf` |
| Built for | DGX Spark only: Linux aarch64, GPU code for `sm_121a` |
| Compilers | CUDA 13.0 (nvcc 13.0.88), GCC 13.3.0 |
| Weights | `dealignai/Ling-3.3-flash-UNCENSORED-JANGT1.5` at `007b43c0f9ce6440ad622a32c25a2dc370a6586b` (not in the archive) |
| Drafter | `inclusionAI/Ling-3.3-flash-dspark` at `75169994ab632375fed7c84011b090390ab04abc` (not in the archive) |

**You can't rebuild these files yourself today**, because our fork is private. The checksums let you check that you have the files we tested.

| File | What it is | SHA-256 |
|---|---|---|
| `ling33_serve` | the engine and API server | `c24e42faf0452ded6b14713100fffcde1f709ee9344905996cf4bd05d4c157ff` |
| `ling33_pack` | turns the download into one file for the engine | `29d9153d2aefab93c9355bc01c509daa52b4b6d8c8205feacc6f81db0d2a72c0` |
| `ling33_trellis` | makes the 3-bit attention file from the finished weight file | `53d3ebb242b53be77e49a3bdeeeb15ac33230d5773ee4166168fd2f6cd2b4f41` |
| `ling33_worker` | second-Spark helper, not used on one Spark | `506418a5021a83f245c2f6a42c7872c47fbce6bdc43cedbc76496436bd5e2ff4` |

The finished weight file that the installer makes, `rank0.ling33`, should be 109,323,145,216 bytes with SHA-256
`17905a1ecdd620e3c81650a146c7640a26bede141c115780a6a3461ec6087977`. The installer checks the size.
It then makes `rank0.trellis` next to it, the attention matrices at 3 bits.

## What we changed in Eric's engine

Each step below was written for the DGX Spark. Eric's main already has many of our earlier Ling fixes.

- Attention and dense parts can be stored at 4 bits (`--q4`), and memory is read in whole 64-byte pieces, which is how a Spark hands it out.
- Attention matrices can be stored at 3 bits (`--trellis`), which is less to read from memory for every word.
- Long conversations take less memory (10.9 KB a token instead of 15), and finding the right place in them is faster.
- The expert layers use the chip's matrix units for short steps, and the shared expert runs beside the others.
- The server no longer waits 4 ms between two streamed words.
- Text can be copied from the chat up to 15 words at a time, also when sampling.
- Any GPU job that is refused stops the engine instead of giving wrong words.
