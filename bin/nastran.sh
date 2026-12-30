#!/usr/bin/env bash
set -uo pipefail

DEBUG_MODE=false
REBUILD_MODE=false
SKIP_TESTS=false
REBUILD_WORDS=""
INPUT_FILE=""
OPTP_FILE="${OPTPNM:-none}"
DICT_IN=""

SCRIPT_PATH="$(readlink -f "$0")"
NASTHOME="$(dirname "$(dirname "$SCRIPT_PATH")")"
if [[ ! -d "$NASTHOME/mds" && -d "$HOME/NASTRAN-95/mds" ]]; then
  NASTHOME="$HOME/NASTRAN-95"
fi

usage() {
  cat <<USAGE
Usage: $(basename "$0") [options] <input_file.inp>
       $(basename "$0") --rebuild [MAX_WORDS] [--skip-tests]

Options:
  -o, --optp <file.nptp>    Old Problem Tape (OPTP) for restart runs
  -r, --rscards <file.dic>  Restart dictionary file to link as RSCARDS
  -d, --debug               Launch NASTRAN inside gdb
      --rebuild [MAX_WORDS] Check build tools, size LENOPC for host RAM (or MAX_WORDS),
                            compile, install system-wide, and run verification suite
      --skip-tests          Skip ./run_tests.sh during --rebuild
  -h, --help                Show this help message

Memory Tuning:
  By default, NASTRAN splits compile-time LENOPC 50% Open Core / 50% In-Memory DB.
  Override per run with: OCMEM=<words> DBMEM=<words> $(basename "$0") <input.inp>
USAGE
}

check_build_deps() {
  echo "[1/4] Checking build prerequisites (make, gfortran)..."
  local missing=()
  command -v make >/dev/null 2>&1 || missing+=("make")
  if ! command -v gfortran >/dev/null 2>&1 && ! command -v f77 >/dev/null 2>&1; then
    missing+=("gfortran")
  fi
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "ERROR: Missing required build tools: ${missing[*]}" >&2
    echo "Install them on Debian/Ubuntu with:" >&2
    echo "  sudo apt-get update && sudo apt-get install -y build-essential gfortran" >&2
    exit 10
  fi
  echo "      OK: make and gfortran found."

  if [[ -r /proc/meminfo ]]; then
    local mem_kib swap_kib total_kib
    mem_kib=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
    swap_kib=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)
    total_kib=$((mem_kib + swap_kib))
    if (( total_kib < 3670016 )); then
      echo "WARNING: Low total memory detected ($((mem_kib / 1024)) MB RAM + $((swap_kib / 1024)) MB swap)." >&2
      echo "         Compiling Fortran sources with gfortran may run out of memory without >= 2 GB swap." >&2
      echo "         To add a 2 GB swapfile first, run:" >&2
      echo "           sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile" >&2
      sleep 3
    fi
  fi
}

rebuild_solver() {
  echo "============================================================"
  echo " NASTRAN-95 Automated Build, Install & Verification Pipeline"
  echo "============================================================"
  check_build_deps

  if [[ ! -d "$NASTHOME/mds" ]]; then
    echo "ERROR: Source tree not found at $NASTHOME. Cannot rebuild." >&2
    exit 11
  fi

  echo "[2/4] Configuring compile-time memory workspace for this machine..."
  if [[ -n "$REBUILD_WORDS" ]]; then
    MAX_WORDS="$REBUILD_WORDS" "$NASTHOME/scripts/configure_mem.sh"
  else
    "$NASTHOME/scripts/configure_mem.sh"
  fi

  echo "[3/4] Compiling solver and installing system-wide..."
  make -j1 -C "$NASTHOME" || exit 12
  if [[ -w "/usr/local/bin" && -w "/usr/local" ]]; then
    make -C "$NASTHOME" install
    mkdir -p /usr/local/share/nastran
    cp -a "$NASTHOME/rf" "$NASTHOME/alt" /usr/local/share/nastran/
    cp -a "$NASTHOME/bin/nastran.sh" /usr/local/bin/nastran.sh
  else
    echo "      Installing to /usr/local/bin and /usr/local/share/nastran (sudo required)..."
    sudo make -C "$NASTHOME" install
    sudo mkdir -p /usr/local/share/nastran
    sudo cp -a "$NASTHOME/rf" "$NASTHOME/alt" /usr/local/share/nastran/
    sudo cp -a "$NASTHOME/bin/nastran.sh" /usr/local/bin/nastran.sh
  fi
  echo "      Installed: /usr/local/bin/nastran, /usr/local/bin/nastran.sh, /usr/local/share/nastran/{rf,alt}"

  if [[ "$SKIP_TESTS" == false && -x "$NASTHOME/run_tests.sh" ]]; then
    echo "[4/4] Running 132-deck verification test suite (this takes ~25 seconds)..."
    sleep 4
    SOLVER="/usr/local/bin/nastran" "$NASTHOME/run_tests.sh" || {
      echo "ERROR: Verification suite reported failures. Check $NASTHOME/test_results/summary.txt" >&2
      exit 13
    }
  else
    echo "[4/4] Skipping verification suite (--skip-tests)."
  fi

  echo "============================================================"
  echo " NASTRAN-95 is ready! Run any job with: nastran.sh model.inp"
  echo "============================================================"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--debug) DEBUG_MODE=true; shift ;;
    -o|--optp) OPTP_FILE="$2"; shift 2 ;;
    -r|--rscards) DICT_IN="$2"; shift 2 ;;
    --skip-tests) SKIP_TESTS=true; shift ;;
    --rebuild)
      REBUILD_MODE=true
      if [[ $# -ge 2 && "$2" =~ ^[0-9]+$ ]]; then
        REBUILD_WORDS="$2"; shift 2
      else
        shift
      fi ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)
      [[ -n "$INPUT_FILE" ]] && { echo "Error: Pass only one input file." >&2; exit 2; }
      INPUT_FILE="$1"; shift ;;
  esac
done

if [[ "$REBUILD_MODE" == true ]]; then
  rebuild_solver
  [[ -z "$INPUT_FILE" ]] && exit 0
fi

[[ -z "$INPUT_FILE" ]] && { usage >&2; exit 1; }
[[ ! -f "$INPUT_FILE" ]] && { echo "Error: Input file not found: $INPUT_FILE" >&2; exit 3; }

INPUT_ABS="$(readlink -f "$INPUT_FILE")"
INPUT_DIR="$(dirname "$INPUT_ABS")"
FILE_NAME="$(basename "$INPUT_ABS")"
BASE_NAME="${FILE_NAME%.*}"

if [[ -d "$NASTHOME/rf" ]]; then
  export RFDIR="$NASTHOME/rf"
elif [[ -d "/usr/local/share/nastran/rf" ]]; then
  export RFDIR="/usr/local/share/nastran/rf"
else
  echo "Error: Rigid format directory (rf/) not found. Run: $(basename "$0") --rebuild" >&2; exit 4
fi

ALT_DIR=""
[[ -d "$NASTHOME/alt" ]] && ALT_DIR="$NASTHOME/alt"
[[ -z "$ALT_DIR" && -d "/usr/local/share/nastran/alt" ]] && ALT_DIR="/usr/local/share/nastran/alt"

if [[ -x "/usr/local/bin/nastran" ]]; then
  SOLVER="/usr/local/bin/nastran"
elif [[ -x "$NASTHOME/mds/nastran" ]]; then
  SOLVER="$NASTHOME/mds/nastran"
else
  echo "Error: nastran executable not found. Run: $(basename "$0") --rebuild" >&2; exit 5
fi

if [[ "$OPTP_FILE" != "none" && "$OPTP_FILE" != "NONE" ]]; then
  [[ ! -f "$OPTP_FILE" ]] && { echo "Error: OPTP restart file not found: $OPTP_FILE" >&2; exit 6; }
  OPTP_FILE="$(readlink -f "$OPTP_FILE")"
fi

if [[ -n "$DICT_IN" ]]; then
  [[ ! -f "$DICT_IN" ]] && { echo "Error: RSCARDS dictionary file not found: $DICT_IN" >&2; exit 7; }
  DICT_IN="$(readlink -f "$DICT_IN")"
fi

cd "$INPUT_DIR" || exit 1

CREATED_LINKS=()
if [[ -n "$ALT_DIR" ]]; then
  for f in "$ALT_DIR"/*; do
    fname="$(basename "$f")"
    if [[ ! -e "$fname" ]]; then
      ln -s "$f" "$fname"
      CREATED_LINKS+=("$fname")
    fi
  done
fi

if [[ -n "$DICT_IN" && ! -e "RSCARDS" ]]; then
  ln -s "$DICT_IN" "RSCARDS"
  CREATED_LINKS+=("RSCARDS")
fi

SCR_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nastran_${BASE_NAME}.XXXXXX")"
cleanup() {
  rm -rf "$SCR_DIR"
  for link in "${CREATED_LINKS[@]}"; do
    [[ -L "$link" ]] && rm -f "$link"
  done
}
trap cleanup EXIT

export PROJ="." DIRCTY="$SCR_DIR" FT05="$FILE_NAME" FT06="./$BASE_NAME.out"
export LOGNM="./$BASE_NAME.log" OPTPNM="$OPTP_FILE" NPTPNM="./$BASE_NAME.nptp"
export DICTNM="./$BASE_NAME.dic" PLTNM="./$BASE_NAME.plt2" PUNCHNM="./$BASE_NAME.pnh"
export OUT11="./$BASE_NAME.out11" IN12="./$BASE_NAME.plt" FTN15="./$BASE_NAME.out15"
export SOF1="${SOF1:-./$BASE_NAME.sof1}" SOF2="${SOF2:-./$BASE_NAME.sof2}"
export FTN11="${FTN11:-none}" FTN12="${FTN12:-none}" FTN13="${FTN13:-none}" FTN14="${FTN14:-none}"
export FTN16="${FTN16:-none}" FTN17="${FTN17:-none}" FTN18="${FTN18:-none}" FTN19="${FTN19:-none}"
export FTN20="${FTN20:-none}" FTN21="${FTN21:-none}" FTN22="${FTN22:-none}" FTN23="${FTN23:-none}"

MEM_MODE="Automatic (50% Open Core / 50% In-Memory DB)"
if [[ -n "${OCMEM:-}" || -n "${DBMEM:-}" ]]; then
  MEM_MODE="Custom override (OCMEM=${OCMEM:-auto}, DBMEM=${DBMEM:-auto})"
  [[ -n "${OCMEM:-}" ]] && export OCMEM
  [[ -n "${DBMEM:-}" ]] && export DBMEM
fi

echo "=== Starting NASTRAN-95 Job: $FILE_NAME ==="
echo "  Solver  : $SOLVER"
echo "  WorkDir : $INPUT_DIR"
echo "  Output  : $INPUT_DIR/$BASE_NAME.out"
echo "  Memory  : $MEM_MODE"
[[ "$OPTP_FILE" != "none" ]] && echo "  Restart : OPTP=$OPTP_FILE"

if [[ "$DEBUG_MODE" == true ]]; then
  exec gdb --args "$SOLVER" "$FILE_NAME"
fi

START_TS=$(date +%s)
"$SOLVER" "$FILE_NAME"
RUN_RC=$?
END_TS=$(date +%s)
ELAPSED=$((END_TS - START_TS))

OUT_FILE="./$BASE_NAME.out"
LOG_FILE="./$BASE_NAME.log"

dissect_run() {
  local oc_alloc="" db_alloc="" db_pct="" disk_blks="" unused_core="" eps_val=""
  if [[ -f "$LOG_FILE" ]]; then
    oc_alloc=$(awk '/LENGTH \(IN WORDS\) OF OPEN CORE ALLOCATED/ {print $NF}' "$LOG_FILE" | tail -n1)
    db_alloc=$(awk '/LENGTH \(IN WORDS\) OF IN-MEMORY DATA BASE ALLOCATED/ {print $NF}' "$LOG_FILE" | tail -n1)
    db_pct=$(awk '/PERCENTAGE OF IN-MEMORY DATA USED/ {print $NF}' "$LOG_FILE" | tail -n1)
    disk_blks=$(awk '/TOTAL BLOCKS WRITTEN TO DISK/ {v=$NF; if(v>=2000000000) v-=2000000000; print v}' "$LOG_FILE" | tail -n1)
  fi
  if [[ -f "$OUT_FILE" ]]; then
    unused_core=$(awk '/UNUSED CORE =/ {sub(/.*UNUSED CORE =[[:space:]]*/, ""); print $1}' "$OUT_FILE" | tail -n1)
    eps_val=$(awk '/EPSILON SUB E =/ {print $NF}' "$OUT_FILE" | tail -n1)
  fi

  echo ""
  echo "=== NASTRAN Run Dissection ($BASE_NAME — ${ELAPSED}s) ==="
  [[ -n "$oc_alloc" ]] && echo "  Open Core Allocated : $oc_alloc words ($((oc_alloc * 4 / 1048576)) MB)"
  [[ -n "$db_alloc" ]] && echo "  In-Memory DB Alloc  : $db_alloc words ($((db_alloc * 4 / 1048576)) MB)"
  [[ -n "$db_pct"   ]] && echo "  In-Memory DB Used   : $db_pct (Disk spill blocks: ${disk_blks:-0})"
  [[ -n "$unused_core" ]] && echo "  Decomposition Unused: $unused_core words"
  [[ -n "$eps_val"  ]] && echo "  Numerical Residual  : EPSILON SUB E = $eps_val"

  if [[ $RUN_RC -eq 137 ]]; then
    echo "  STATUS: KILLED BY OS (OOM / SIGKILL - exit 137)"
    echo "  ADVICE: Total workspace exceeded available RAM. Rebuild with a smaller LENOPC:"
    echo "          $(basename "$0") --rebuild 250000000"
    return 1
  fi
  if [[ ! -f "$OUT_FILE" ]] || ! grep -q "END OF JOB" "$OUT_FILE"; then
    echo "  STATUS: CRASHED (exit code $RUN_RC, no END OF JOB marker)"
    echo "  ADVICE: Check $OUT_FILE and $LOG_FILE, or run with --debug to inspect in gdb."
    return 1
  fi
  if grep -qE "INSUFFICIENT.*CORE|USER FATAL MESSAGE.*(3008|3052)" "$OUT_FILE"; then
    echo "  STATUS: FAILED — INSUFFICIENT OPEN CORE (OCMEM)"
    if [[ -n "$oc_alloc" && -n "$db_alloc" ]]; then
      local total=$((oc_alloc + db_alloc))
      local new_oc=$(( (total * 3) / 4 ))
      local new_db=$(( total - new_oc ))
      echo "  ADVICE: Shift ratio toward Open Core (75% OCMEM / 25% DBMEM):"
      echo "          OCMEM=$new_oc DBMEM=$new_db $(basename "$0") $FILE_NAME"
    fi
    return 1
  fi
  if grep -qE "USER FATAL MESSAGE|SYSTEM FATAL MESSAGE" "$OUT_FILE"; then
    local fmsg
    fmsg=$(grep -m1 "FATAL MESSAGE" "$OUT_FILE" | sed 's/^[0-9]*//;s/  */ /g')
    echo "  STATUS: FAILED — $fmsg"
    echo "  ADVICE: Inspect $OUT_FILE around the message above."
    return 1
  fi

  echo "  STATUS: SUCCESS (Normal Termination)"
  if [[ "$disk_blks" =~ ^[0-9]+$ && "$disk_blks" -gt 50000 && "$disk_blks" -lt 100000000 && -n "$oc_alloc" && -n "$db_alloc" ]]; then
    local total=$((oc_alloc + db_alloc))
    local new_oc=$(( total / 4 ))
    local new_db=$(( total - new_oc ))
    echo "  TIP   : High scratch disk spill ($disk_blks blocks). Speed up I/O with:"
    echo "          OCMEM=$new_oc DBMEM=$new_db $(basename "$0") $FILE_NAME"
  fi
  return 0
}

dissect_run
