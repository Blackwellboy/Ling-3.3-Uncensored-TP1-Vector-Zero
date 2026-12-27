#!/usr/bin/env bash
# Ling 3.3 Uncensored TP1 Vector Zero installer (one DGX Spark). Safe to re-run: finished steps are skipped.
# Options: DATA (default ~/vectorzero-data), KEEP_SOURCE=1 (keep the download), NO_START=1, SMALL_ATTENTION=0 (skip step 5)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="${DATA:-$HOME/vectorzero-data}"; CONF="${VZ_CONF:-$HOME/.config/vectorzero.conf}"
HF_REPO="dealignai/Ling-3.3-flash-UNCENSORED-JANGT1.5"; HF_REV="007b43c0f9ce6440ad622a32c25a2dc370a6586b"
# The drafter (guesses words ahead) comes from the model's makers at full precision and is packed at 4 bits: faster than the 1-bit one in the pack.
DR_REPO="inclusionAI/Ling-3.3-flash-dspark"; DR_REV="75169994ab632375fed7c84011b090390ab04abc"
SRC="$DATA/source"; PACK="$DATA/pack"; ENGINE="$DATA/engine"; DONE="$PACK/.made-from-$HF_REV-$DR_REV"; SIZE=109323145216   # finished file, bytes
MINE="${VZ_SETTINGS:-$(dirname "$CONF")/vectorzero-settings.env}"; SMALL="${SMALL_ATTENTION:-}"   # your own settings, see README
. "$HERE/profiles/one-spark.env"; [ ! -f "$MINE" ] || . "$MINE"; SMALL="${SMALL:-$SMALL_ATTENTION}"
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
die() { printf '\033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

say "1/6 Checking this Spark"
[ "$(uname -m)" = aarch64 ] && [[ "$(nvidia-smi --query-gpu=name --format=csv,noheader)" == *GB10* ]] || die "this is not a DGX Spark"
[ -e /usr/local/cuda/lib64/libcublasLt.so.13 ] && [ -e /usr/local/cuda/lib64/libcudart.so.13 ] || die "CUDA 13 libraries missing in /usr/local/cuda/lib64 (install cuda-toolkit-13-0)"
[ -f "$DONE" ] || [ -f "$SRC/.checked-$HF_REV-$DR_REV" ] || command -v hf >/dev/null || die "install the Hugging Face command line tool first (it isn't on a Spark by default): pip install -U 'huggingface_hub[cli]'"
mkdir -p "$PACK" "$ENGINE" "$SRC" "$(dirname "$CONF")"

say "2/6 Engine"
(cd "$HERE/engine" && sha256sum -c --quiet engine.sha256) || die "engine file damaged; pull the repo again"
tar -xzf "$HERE/engine/ling33-engine.tar.gz" -C "$ENGINE"
if LD_LIBRARY_PATH=/usr/local/cuda/lib64 ldd "$ENGINE/ling33_serve" | grep "not found"; then die "libraries missing (see above; libibverbs1 comes from: sudo apt install libibverbs1)"; fi

say "3/6 Weights from Hugging Face ($HF_REPO, about 98 GiB) and the drafter ($DR_REPO, 12 GiB)"
if [ -f "$DONE" ]; then echo "  already in place"
elif [ ! -f "$SRC/.checked-$HF_REV-$DR_REV" ]; then
  have=$(du -s --block-size=1G "$SRC" | cut -f1); free=$(df --output=avail --block-size=1G "$DATA" | tail -1 | tr -d ' ')
  [ $((free + have)) -ge 230 ] || die "this needs about 230 GiB free in $DATA while installing (has $((free + have)))"
  echo "  read the licence on the model page first: https://huggingface.co/$HF_REPO"
  hf download "$HF_REPO" --revision "$HF_REV" --exclude "dspark/*" --local-dir "$SRC"
  hf download "$DR_REPO" draft_model.safetensors --revision "$DR_REV" --local-dir "$SRC/drafter"
  echo "  checking every weight file against its published checksum (a few minutes)"
  (cd "$SRC" && sha256sum -c --quiet "$HERE/weights.sha256") || die "a weight file is damaged; delete the one named above from $SRC and run again"
  touch "$SRC/.checked-$HF_REV-$DR_REV"
fi

say "4/6 One file for the engine"
if [ ! -f "$DONE" ]; then
  "$ENGINE/ling33_pack" --model "$SRC" --dspark "$SRC/drafter/draft_model.safetensors" --out "$PACK" --tp 1 | tail -3
  [ "$(stat -c %s "$PACK/rank0.ling33" 2>/dev/null)" = "$SIZE" ] && [ -s "$PACK/tokenizer.json" ] || die "the finished file is missing or has the wrong size"
  rm -f "$PACK/rank0.trellis"; touch "$DONE"
fi
if [ -f "$SRC/.checked-$HF_REV-$DR_REV" ] && [ "${KEEP_SOURCE:-0}" != 1 ]; then
  echo "  removing the downloaded parts that are now inside the finished file (KEEP_SOURCE=1 keeps them)"
  rm -f "$SRC"/model-*.safetensors "$SRC"/drafter/*.safetensors "$SRC/.checked-$HF_REV-$DR_REV"
fi

say "5/6 Attention at 3 bits (10 to 25 minutes, only once)"
if [ "$SMALL" != 1 ]; then echo "  skipped. To keep the server at 4 bits, put SMALL_ATTENTION=0 in $MINE"
elif [ -f "$PACK/rank0.trellis" ]; then echo "  already in place"
else "$ENGINE/ling33_trellis" --pack "$PACK" --bits 3.0 --threads 10 ||   # all 20 made a board of ours very hot
     die "could not make the 3-bit file; SMALL_ATTENTION=0 installs without it"
fi
printf 'DATA="%s"\n' "$DATA" > "$CONF"; chmod +x "$HERE/vectorzero"

if [ "${NO_START:-0}" = 1 ]; then say "Done. Start with: $HERE/vectorzero start"; exit 0; fi
say "6/6 Start and a short test"
"$HERE/vectorzero" start
bash "$HERE/tools/smoke.sh" 127.0.0.1 "$PORT"
say "Ready. Stop: $HERE/vectorzero stop   Start: $HERE/vectorzero start"
