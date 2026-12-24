#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# One release of the VIC-X core, from this checkout's sources to the file that goes on the SD card (docs/vicx/RELEASE.md).
#
#   tools/vicx_release.sh                     the whole way: bitstream (Vivado, one to two hours), application, bundle
#   tools/vicx_release.sh --bit <file> [--bit-commit <8 hex>]
#                                             application and bundle for a bitstream that is already built
#   options:  --build-dir <name>   Vivado's output folder in designs/c64_basic [build_vx_<variant>]
#             --out <file>         the bundle [dist/<id>-<variant>.cor]
#             --reports            also copy the build's figures and reports to docs/vicx/builds/<variant>/
#
# What is built is what vicx.env says (variant, version, name, cut list). Nothing of a released trx64u.cor is used:
#   1. the bitstream: designs/c64_basic/run_vivado.sh with vicx.env's TRX_SID and TRX_CUT, its own cache folder per variant;
#      a build whose worst setup slack is negative stops here;
#   2. the application: software/trx64u (this repository's sources) against the SDK pinned in software/trx64u/sdk.pin, linked in
#      the build image the upstream CI uses (pinned by digest below), run with docker. Only software/, tools/, ci/ and the font
#      folder are visible in the container, not the rest of the checkout;
#   3. the bundle: software/trx64u/pack_cor.sh with the id, name and tile name of vicx.env (the descriptor's name follows the
#      name, the application compares the two), then the manifest gets vicx_commit, vicx_cut, vicx_variant and vicx_source.
#
# Needs: Git Bash (or any sh), docker, python (for the last check), and for step 1 Vivado (VIVADO names its start file, see
# run_vivado.sh). VICX_IMAGE names another build image, DOCKER another container program.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
env_get() { sed -n "s/^$1=//p" "$ROOT/vicx.env" | tr -d '\r'; }
VARIANT="$(env_get VICX_VARIANT)"; VERSION="$(env_get VICX_VERSION)"; ID="$(env_get VICX_ID)"; NAME="$(env_get VICX_NAME)"
SHORT="$(env_get VICX_SHORT)"; VXC="$(env_get VICX_COMMIT)"; SID="$(env_get VICX_SID)"; CUT="$(env_get VICX_CUT)"
FEAT="$(env_get VICX_FEAT)"; FEAT="${FEAT:-31}"; FEAT2="$(env_get VICX_FEAT2)"; SHARED="$(env_get VICX_SHARED)"; SPR="$(env_get VICX_SPR)"; SPRLINE="$(env_get VICX_SPRLINE)"; PASSES="$(env_get VICX_PASSES)"
for v in VARIANT VERSION ID NAME SHORT VXC SID CUT FEAT2 SHARED SPR SPRLINE; do eval "[ -n \"\$$v\" ]" || { echo "vicx.env: a setting is missing ($v)" >&2; exit 1; }; done
case " $CUT " in
    *" wifi "*) [ "$VARIANT" = eth ]  || { echo "vicx.env: VICX_CUT holds wifi, so VICX_VARIANT has to be eth" >&2; exit 1; } ;;
    *" eth "*)  [ "$VARIANT" = wifi ] || { echo "vicx.env: VICX_CUT holds eth, so VICX_VARIANT has to be wifi" >&2; exit 1; } ;;
    *)          [ "$VARIANT" = both ] || { echo "vicx.env: VICX_CUT holds neither wifi nor eth, so VICX_VARIANT has to be both" >&2; exit 1; } ;;
esac
IMAGE="${VICX_IMAGE:-ghcr.io/jondalar/trx64u-build@sha256:706a976b56de400970d5af3bac9358d063c1d87defe6a3630d3ed26c5bae0c08}"
DOCKER="${DOCKER:-docker}"
PY=python3; "$PY" -c 1 >/dev/null 2>&1 || PY=python

BIT= BITC= BDIR="build_vx_$VARIANT" OUT="$ROOT/dist/$ID-$VARIANT.cor" REPORTS=no
while [ $# -gt 0 ]; do
    case "$1" in
        --bit) BIT="$2"; shift 2 ;;
        --bit-commit) BITC="$2"; shift 2 ;;
        --build-dir) BDIR="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --reports) REPORTS=yes; shift ;;
        *) sed -n '3,12p' "$0"; exit 2 ;;
    esac
done
HEAD8="$(git -C "$ROOT" rev-parse --short=8 HEAD)"
DIRTY=; [ -z "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ] || DIRTY=+changes
D="$ROOT/designs/c64_basic"

# ---- 1. the bitstream
if [ -z "$BIT" ]; then
    rootw="$ROOT"; command -v cygpath >/dev/null 2>&1 && rootw="$(cygpath -m "$ROOT")"
    echo ">>> bitstream: $BDIR, TRX_SID=$SID TRX_CUT=\"$CUT\", CAP_FEAT $FEAT, CAP_FEAT2 $FEAT2, shared layers $SHARED, sprites $SPR/$SPRLINE"
    sh "$D/run_vivado.sh" "$BDIR" "TRX_SID=$SID" "TRX_CUT=$CUT" "TRX_VICX_FEAT=$FEAT" "TRX_VICX_FEAT2=$FEAT2" "TRX_VICX_SHARED=$SHARED" \
        "TRX_VICX_SPR=$SPR" "TRX_VICX_SPRLINE=$SPRLINE" "TRX_PASSES=$PASSES" "TRX_CACHE=${TRX_CACHE:-$rootw/.cache/$VARIANT}"
    BIT="$D/$BDIR/c64_basic.bit"
    [ -n "$BITC" ] || BITC="$HEAD8"
fi
[ -f "$BIT" ] || { echo "no bitstream $BIT" >&2; exit 1; }
[ -n "$BITC" ] || { echo "--bit needs --bit-commit <8 hex>: the commit the bitstream was built from" >&2; exit 1; }
# the build's own log, when the bitstream lies in a build folder: the cut list it was built with and its worst setup slack
WNS= LUT= BRAM=
BD="$(cd "$(dirname "$BIT")" && pwd)"
LOG="$BD.out"
SRCLOG=
if [ -f "$LOG" ]; then
    # a run of more_passes.tcl went on from another build's checkpoint: that build's log has the cut list and the first steps
    src="$(sed -n 's|^=== more passes from \(.*\)/opt\.dcp.*|\1|p' "$LOG" | tr -d '\r' | head -1)"
    if [ -n "$src" ]; then
        SRCLOG="$src.out"
        [ -f "$SRCLOG" ] || { echo "$LOG went on from $src, whose log $SRCLOG is not there" >&2; exit 1; }
    fi
    got="$(sed -n 's/^=== VIC-X build: cut {\(.*\)}.*/\1/p' "${SRCLOG:-$LOG}" | tr -d '\r' | head -1)"
    [ "$got" = "$CUT" ] || { echo "$LOG was built with the cut list \"$got\", vicx.env says \"$CUT\"" >&2; exit 1; }
    got="$(sed -n 's/^=== VIC-X: \(CAP_FEAT2 .*\)/\1/p' "${SRCLOG:-$LOG}" | tr -d '\r' | head -1)"
    want="CAP_FEAT2 $FEAT2, shared layer engine $SHARED, sprites $SPR/$SPRLINE"
    [ "$got" = "$want" ] || { echo "$LOG was built with \"$got\", vicx.env says \"$want\"" >&2; exit 1; }
    WNS="$(sed -n 's/^=== kept: .*(WNS \(.*\) ns).*/\1/p' "$LOG" | tr -d '\r' | tail -1)"
    [ -n "$WNS" ] || WNS="$(sed -n 's/^=== impl pass 1 .*: WNS \(.*\) ns.*/\1/p' "$LOG" | tr -d '\r' | tail -1)"
    case "$WNS" in ''|-*) echo "the build's worst setup slack is '$WNS' ns: no release from a build that misses timing" >&2; exit 1 ;; esac
    LUT="$(sed -n 's/^| Slice LUTs *| *\([0-9]*\) .*/\1/p' "$BD/utilization.rpt" | head -1)"
    BRAM="$(sed -n 's/^| Block RAM Tile *| *\([0-9.]*\) .*/\1/p' "$BD/utilization.rpt" | head -1)"
    echo ">>> bitstream $BIT: $LUT LUT, $BRAM block RAM tiles, WNS $WNS ns"
else
    echo ">>> bitstream $BIT (no build log next to it: timing and cut list not checked)"
fi

# ---- 2. and 3. the application and the bundle, in the build image
T="$ROOT/software/trx64u"
mkdir -p "$T/build/cor/in" "$(dirname "$OUT")"
cp "$BIT" "$T/build/cor/in/c64_basic.bit"
rw="$ROOT"; command -v cygpath >/dev/null 2>&1 && rw="$(cygpath -m "$ROOT")"
echo ">>> application and bundle: $NAME ($ID), version $VERSION-$VARIANT"
MSYS_NO_PATHCONV=1 "$DOCKER" run --rm -e "COR_ID=$ID" -e "COR_NAME=$NAME" -e "COR_SHORT=$SHORT" \
    -v "$rw/software:/trx/software" -v "$rw/tools:/trx/tools:ro" -v "$rw/ci:/trx/ci:ro" \
    -v "$rw/designs/c64_basic/mem:/trx/designs/c64_basic/mem:ro" -w /trx "$IMAGE" sh -c '
        set -e
        [ -f software/trx64u/.sdk/trx64-sdk-$(sed -n "s/^sdk_version=//p" software/trx64u/sdk.pin)/VERSION ] || sh software/trx64u/fetch_sdk.sh --release
        sh software/trx64u/pack_cor.sh --bit software/trx64u/build/cor/in/c64_basic.bit --bit-commit "$1" --version "$2" \
            --out /trx/software/trx64u/build/cor/out.cor > software/trx64u/build/pack.out 2>&1 || { tail -40 software/trx64u/build/pack.out; exit 1; }
        python3 -I tools/vicx_stamp.py software/trx64u/build/cor/out.cor "vicx_commit=$3" "vicx_cut=$4" "vicx_variant=$5" "vicx_source=$6"
        python3 -I software/trx64u/.sdk/trx64-sdk-*/tools/cor_pack.py check software/trx64u/build/cor/out.cor > /dev/null
    ' sh "$BITC" "$VERSION-$VARIANT" "$VXC" "$CUT" "$VARIANT" "$HEAD8$DIRTY"
cp "$T/build/cor/out.cor" "$OUT"
SUM="$( (sha256sum "$OUT" 2>/dev/null || shasum -a 256 "$OUT") | cut -d' ' -f1)"
echo ">>> $OUT"
echo "    $NAME ($ID, tile $SHORT) $VERSION-$VARIANT; bitstream of $BITC, application of $HEAD8$DIRTY, VIC-X $VXC"
echo "    sha256 $SUM"

# ---- the figures and reports that stay with the branch
if [ "$REPORTS" = yes ]; then
    [ -f "$LOG" ] || { echo "--reports: no build log next to the bitstream" >&2; exit 1; }
    R="$ROOT/docs/vicx/builds/$VARIANT"
    mkdir -p "$R"
    cp "$BD/utilization.rpt" "$R/utilization.rpt"
    # the timing summary's head: the design's worst slacks and the table per clock (the paths are in the build folder)
    sed -n '/^| Design Timing Summary/,/^| Timing Details/p' "$BD/timing.rpt" | sed '$d' > "$R/timing_summary.rpt"
    # (of a more_passes.tcl run: the first build's steps up to its checkpoint, then the run's own)
    { [ -z "$SRCLOG" ] || grep -E '^=== ' "$SRCLOG"; grep -E '^=== ' "$LOG"; } | tr -d '\r' \
        | sed -e "s|[A-Za-z]:/[^ ]*/\.cache/|.cache/|g" -e "s|[A-Za-z]:/[^ ]*/designs/c64_basic/||g" > "$R/build_steps.txt"
    {
        echo "name=$NAME"; echo "id=$ID"; echo "variant=$VARIANT"; echo "version=$VERSION-$VARIANT"
        echo "bitstream_commit=$BITC"; echo "application_commit=$HEAD8$DIRTY"; echo "vicx_commit=$VXC"
        echo "sid=$SID"; echo "cut=$CUT"
        echo "slice_luts=$LUT"; echo "block_ram_tiles=$BRAM"; echo "worst_setup_slack_ns=$WNS"
        echo "bundle=$(basename "$OUT")"; echo "bundle_sha256=$SUM"
        echo "bitstream_sha256=$( (sha256sum "$BIT" 2>/dev/null || shasum -a 256 "$BIT") | cut -d' ' -f1)"
    } > "$R/build.txt"
    echo ">>> reports in docs/vicx/builds/$VARIANT/"
fi
