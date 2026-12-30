#!/usr/bin/env bash
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOLVER="${SOLVER:-$ROOT_DIR/mds/nastran}"
INP_DIR="$ROOT_DIR/inp"
RF_DIR="$ROOT_DIR/rf"
ALT_DIR="$ROOT_DIR/alt"
WORK_ROOT="${WORK_ROOT:-$ROOT_DIR/test_results}"
TIMEOUT_SEC="${TIMEOUT_SEC:-60}"

if [[ ! -x "$SOLVER" ]]; then
  echo "ERROR: Solver executable not found or not executable: $SOLVER" >&2
  echo "Run 'make' in $ROOT_DIR first." >&2
  exit 1
fi

rm -rf "$WORK_ROOT"
mkdir -p "$WORK_ROOT"

# Restart chains: "step1 step2 [step3]"
RESTART_CHAINS=(
  "d01011a d01011b d01011c"
  "d01021a d01021b"
  "d11011a d11011b"
  "t03111a t03111b"
  "t03121a t03121b t03121c"
  "t04021a t04021b"
)

# Decks that are not standalone runnable inputs
is_skipped() {
  case "$1" in
    d01000a) echo "Executive-only header file (no Bulk Data)"; return 0 ;;
    t00001a) echo "Requires external INPUTT4 tape on FTN15"; return 0 ;;
  esac
  return 1
}

# Decks handled inside RESTART_CHAINS
is_chain_member() {
  local target="$1"
  for chain in "${RESTART_CHAINS[@]}"; do
    for step in $chain; do
      [[ "$step" == "$target" ]] && return 0
    done
  done
  return 1
}

pass_count=0
fail_count=0
skip_count=0
SUMMARY="$WORK_ROOT/summary.txt"
: > "$SUMMARY"

run_case() {
  local base="$1"
  local optp_file="${2:-none}"
  local prev_dic="${3:-}"
  local workdir="$WORK_ROOT/$base"

  rm -rf "$workdir"
  mkdir -p "$workdir/scr"

  # Link DMAP alter files (e.g., COSHYD1) if alt/ exists
  if [[ -d "$ALT_DIR" ]]; then
    ln -s "$ALT_DIR"/* "$workdir/" 2>/dev/null || true
  fi

  local raw_inp="$INP_DIR/$base.inp"
  local run_inp="$workdir/$base.inp"

  if [[ -n "$prev_dic" && -f "$prev_dic" ]]; then
    if grep -qi 'READFILE.*RSCARDS' "$raw_inp"; then
      cp "$raw_inp" "$run_inp"
      cp "$prev_dic" "$workdir/RSCARDS"
    else
      # Inject restart dictionary cards right before CEND
      awk -v dic="$prev_dic" '
        BEGIN { inserted = 0 }
        /^[[:space:]]*CEND/ && !inserted {
          while ((getline line < dic) > 0) print line
          close(dic)
          inserted = 1
        }
        { print }
      ' "$raw_inp" > "$run_inp"
    fi
  else
    cp "$raw_inp" "$run_inp"
  fi

  (
    cd "$workdir" || exit 1
    export PROJ="$PWD"
    export DIRCTY="$PWD/scr"
    export RFDIR="$RF_DIR"
    export OCMEM="${OCMEM:-10000000}"
    export DBMEM="${DBMEM:-1000000}"
    export FT05="$base.inp"
    export FT06="$base.out"
    export LOGNM="$PWD/$base.log"
    export OPTPNM="$optp_file"
    export NPTPNM="$PWD/$base.nptp"
    export DICTNM="$PWD/$base.dic"
    export PUNCHNM="$PWD/$base.pnh"
    export PLTNM="$PWD/$base.plt2"
    export FTN11=none FTN12=none FTN13=none FTN14=none FTN15=none
    export FTN16=none FTN17=none FTN18=none FTN19=none FTN20=none FTN21=none
    export SOF1=none SOF2=none SOF3=none SOF4=none SOF5=none
    export SOF6=none SOF7=none SOF8=none SOF9=none SOF10=none

    timeout "$TIMEOUT_SEC" "$SOLVER" >/dev/null 2>&1
  )
  local rc=$?
  local out="$workdir/$base.out"
  local status

  if [[ $rc -eq 124 ]]; then
    status="FAIL (TIMEOUT > ${TIMEOUT_SEC}s)"
  elif [[ ! -f "$out" ]]; then
    status="FAIL (NO OUTPUT, rc=$rc)"
  elif grep -q "USER FATAL MESSAGE\|SYSTEM FATAL MESSAGE" "$out"; then
    local msg
    msg=$(grep -m1 "FATAL MESSAGE" "$out" | sed 's/^[0-9]*//;s/  */ /g')
    status="FAIL ($msg)"
  elif ! grep -q "END OF JOB" "$out"; then
    status="FAIL (CRASHED, rc=$rc)"
  elif grep -q "EPSILON IS LARGER THAN" "$out"; then
    status="FAIL (LARGE EPSILON WARNING 3058)"
  else
    status="PASS"
  fi

  if [[ "$status" == "PASS" ]]; then
    ((pass_count++))
  else
    ((fail_count++))
  fi

  printf "%-14s %s\n" "$base" "$status" | tee -a "$SUMMARY"
}

echo "=== Running NASTRAN-95 64-bit Verification Suite ==="
echo "Solver: $SOLVER"
echo "Output: $WORK_ROOT"
echo ""

# 1. Run all standalone decks
for inp in "$INP_DIR"/*.inp; do
  base=$(basename "$inp" .inp)
  if reason=$(is_skipped "$base"); then
    printf "%-14s SKIP (%s)\n" "$base" "$reason" | tee -a "$SUMMARY"
    ((skip_count++))
    continue
  fi
  if is_chain_member "$base"; then
    continue
  fi
  run_case "$base"
done

# 2. Run multi-step checkpoint/restart chains in order
echo ""
echo "=== Running Multi-Step Checkpoint/Restart Chains ==="
for chain in "${RESTART_CHAINS[@]}"; do
  prev_nptp="none"
  prev_dic=""
  for step in $chain; do
    run_case "$step" "$prev_nptp" "$prev_dic"
    prev_nptp="$WORK_ROOT/$step/$step.nptp"
    prev_dic="$WORK_ROOT/$step/$step.dic"
  done
done

echo ""
echo "===================================================="
printf "SUMMARY: %d PASS, %d FAIL, %d SKIP (Total: %d)\n" \
  "$pass_count" "$fail_count" "$skip_count" "$((pass_count + fail_count + skip_count))"
echo "Full report saved to: $SUMMARY"

[[ $fail_count -eq 0 ]]
