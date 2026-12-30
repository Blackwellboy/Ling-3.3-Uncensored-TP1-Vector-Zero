#!/usr/bin/env bash
# Ling 3.3 Uncensored TP1 Vector Zero installer (one DGX Spark). Safe to re-run: finished steps are skipped.
# Options: DATA (default ~/vectorzero-data), KEEP_SOURCE=1 (keep the download), NO_START=1, SMALL_ATTENTION=0 (skip step 5)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="${VZ_CONF:-$HOME/.config/vectorzero.conf}"
if [ -z "${DATA:-}" ] && [ -f "$CONF" ]; then . "$CONF"; fi
DATA="${DATA:-$HOME/vectorzero-data}"
[[ "$DATA" = /* ]] || DATA="$PWD/$DATA"
HF_REPO="dealignai/Ling-3.3-flash-UNCENSORED-JANGT1.5"; HF_REV="007b43c0f9ce6440ad622a32c25a2dc370a6586b"
# The drafter (guesses words ahead) comes from the model's makers at full precision and is packed at 4 bits: faster than the 1-bit one in the pack.
DR_REPO="inclusionAI/Ling-3.3-flash-dspark"; DR_REV="75169994ab632375fed7c84011b090390ab04abc"
SRC="$DATA/source"; PACK="$DATA/pack"; ENGINE="$DATA/engine"; DONE="$PACK/.made-from-$HF_REV-$DR_REV"; SIZE=109323145216   # finished file, bytes
MINE="${VZ_SETTINGS:-$(dirname "$CONF")/vectorzero-settings.env}"; SMALL="${SMALL_ATTENTION:-}"   # your own settings, see README
. "$HERE/profiles/one-spark.env"; [ ! -f "$MINE" ] || . "$MINE"; SMALL="${SMALL:-$SMALL_ATTENTION}"
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
die() { printf '\033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

pack_ready() {
  [ "$(stat -Lc %s "$PACK/rank0.ling33" 2>/dev/null)" = "$SIZE" ] && [ -s "$PACK/tokenizer.json" ]
}

say "1/6 Checking this Spark"
[ "$(uname -m)" = aarch64 ] && [[ "$(nvidia-smi --query-gpu=name --format=csv,noheader)" == *GB10* ]] || die "this is not a DGX Spark"
[ -e /usr/local/cuda/lib64/libcublasLt.so.13 ] && [ -e /usr/local/cuda/lib64/libcudart.so.13 ] || die "CUDA 13 libraries missing in /usr/local/cuda/lib64 (install cuda-toolkit-13-0)"
if [ -f "$DONE" ]; then
  pack_ready || die "the pack or tokenizer is missing or incomplete. Remove $DONE and run install.sh again to rebuild it"
fi
[ -f "$DONE" ] || [ -f "$SRC/.checked-$HF_REV-$DR_REV" ] || command -v hf >/dev/null || die "install the Hugging Face command line tool first (it isn't on a Spark by default): pip install -U 'huggingface_hub[cli]'"
mkdir -p "$PACK" "$ENGINE" "$SRC" "$(dirname "$CONF")"

if [ ! -f "$DONE" ]; then
  # An interrupted packer (Ctrl+C, power cut) leaves its unfinished copy here, up to 102 GiB.
  rm -rf -- "$PACK"/.ling33-??????
  free=$(df --output=avail --block-size=1 "$PACK" | tail -1)
  if [ ! -f "$SRC/.checked-$HF_REV-$DR_REV" ]; then
    have=$(du -s --block-size=1 "$SRC" | cut -f1)
    (( free + have >= 230 * 1024**3 )) || die "free about 230 GiB in $DATA for the download and pack, then run install.sh again"
  fi
  (( free >= SIZE )) || die "free at least 102 GiB in $PACK for the finished file, then run install.sh again"
fi

say "2/6 Engine"
(cd "$HERE/engine" && sha256sum -c --quiet engine.sha256) || die "engine file damaged; pull the repo again"
stage=$(mktemp -d "$ENGINE/.install.XXXXXXXX")
trap 'rm -f -- "$stage"/ling33_*; rmdir -- "$stage"' EXIT
tar -xzf "$HERE/engine/ling33-engine.tar.gz" -C "$stage"
libs=$(LD_LIBRARY_PATH=/usr/local/cuda/lib64 ldd "$stage/ling33_serve") || die "could not check engine libraries with ldd"
if grep "not found" <<< "$libs"; then die "libraries missing (see above; libibverbs1 comes from: sudo apt install libibverbs1)"; fi

say "3/6 Weights from Hugging Face ($HF_REPO, about 98 GiB) and the drafter ($DR_REPO, 12 GiB)"
if [ -f "$DONE" ]; then echo "  already in place"
elif [ ! -f "$SRC/.checked-$HF_REV-$DR_REV" ]; then
  echo "  read the licence on the model page first: https://huggingface.co/$HF_REPO"
  hf download "$HF_REPO" --revision "$HF_REV" --exclude "dspark/*" --local-dir "$SRC" &&
    hf download "$DR_REPO" draft_model.safetensors --revision "$DR_REV" --local-dir "$SRC/drafter" ||
    die "download stopped. Fix the problem above, then run bash \"$HERE/install.sh\" again"
fi
if [ ! -f "$DONE" ]; then
  # A previous attempt may have checked these files before packing failed.
  echo "  checking every weight file against its published checksum (a few minutes)"
  if ! (cd "$SRC" && sha256sum -c --quiet "$HERE/weights.sha256"); then
    rm -f "$SRC/.checked-$HF_REV-$DR_REV"
    die "a weight file is missing or damaged. Remove the damaged file named above from $SRC and run install.sh again"
  fi
  touch "$SRC/.checked-$HF_REV-$DR_REV"
fi

say "4/6 One file for the engine"
if [ ! -f "$DONE" ]; then
  "$stage/ling33_pack" --model "$SRC" --dspark "$SRC/drafter/draft_model.safetensors" --out "$PACK" --tp 1 | tail -3
  pack_ready || die "the finished file is missing or has the wrong size"
  rm -f "$PACK/rank0.trellis"; touch "$DONE"
fi
if [ -f "$SRC/.checked-$HF_REV-$DR_REV" ] && [ "${KEEP_SOURCE:-0}" != 1 ]; then
  echo "  removing the downloaded parts that are now inside the finished file (KEEP_SOURCE=1 keeps them)"
  while read -r checksum file; do
    rm -f -- "$SRC/$file"
  done < "$HERE/weights.sha256"
  rm -f "$SRC/.checked-$HF_REV-$DR_REV"
fi

say "5/6 Attention at 3 bits (about 10 minutes, only once)"
if [ "$SMALL" != 1 ]; then echo "  skipped. To keep the server at 4 bits, put SMALL_ATTENTION=0 in $MINE"
elif [ -f "$PACK/rank0.trellis" ]; then echo "  already in place"
else "$stage/ling33_trellis" --pack "$PACK" --bits 3.0 --threads 10 ||   # all 20 made a board of ours very hot
     die "could not make the 3-bit file; SMALL_ATTENTION=0 installs without it"
fi
mv -f -- "$stage"/ling33_* "$ENGINE/"
printf 'DATA=%q\n' "$DATA" > "$CONF"; chmod +x "$HERE/vectorzero"

if [ "${NO_START:-0}" = 1 ]; then say "Done. Start with: $HERE/vectorzero start"; exit 0; fi
say "6/6 Start and a short test"
"$HERE/vectorzero" start
bash "$HERE/tools/smoke.sh" 127.0.0.1 "$PORT"
say "Ready. Stop: $HERE/vectorzero stop   Start: $HERE/vectorzero start"
