#!/bin/sh
# Checks that need no cross compiler and no download: Lean 4.19.0, Python 3 and a
# C compiler. LEAN and CC can be set to other executables.
set -eu
cd "$(dirname "$0")"
LEAN=${LEAN:-lean}
CC=${CC:-cc}
"$LEAN" --version | grep -q 'version 4\.19\.0' || { echo "Lean 4.19.0 is required"; exit 1; }
if grep -nwE 'sorry|axiom|native_decide|admit|unsafe' lean/*.lean; then
  echo "forbidden word in a Lean file"; exit 1
fi
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/*; rmdir "$tmp"' EXIT
python3 check_patch.py
for m in Quantizer ShiftAdd; do
  LEAN_PATH="$tmp" "$LEAN" -j1 -o "$tmp/$m.olean" "lean/$m.lean"
  echo "Lean: $m.lean accepted."
done
LEAN_PATH="$tmp" "$LEAN" -j1 lean/Check.lean
echo "Lean: Check.lean accepted (axioms and examples)."
"$CC" -O2 -o "$tmp/check_quantizer" check_quantizer.c
"$tmp/check_quantizer"
echo "All checks passed."
