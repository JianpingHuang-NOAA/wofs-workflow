#!/usr/bin/env bash
# Submit a single initialization; explicit arrays permit member-level retries.
set -euo pipefail
[[ $# -ge 2 && $# -le 3 ]] || { echo "Usage: $0 CONFIG INITIALIZATION [ARRAY]" >&2; exit 1; }
export HOMEwofs="$(cd "$(dirname "$0")/.." && pwd)"
export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"
config="$(realpath "$1")"
cycle="$2"
settings=$("$WOFS_PYTHON" "$HOMEwofs/ush/forecast_config.py" "$config" "$cycle")
eval "$settings"
resources=$("$WOFS_PYTHON" "$HOMEwofs/ush/forecast_config.py" "$config" "$cycle" --resources)
mapfile -t args <<< "$resources"
[[ "${WRF_ALLOW_ANALYSIS_CANDIDATE:-NO}" == YES ]]
: "${WRF_FORECAST_BC_NML:?Set to verified legacy forecast input.nml}"
[[ -s "$WRF_FORECAST_BC_NML" ]]
[[ -s "${WRF_FORECAST_VARS:-$HOMEwofs/parm/wrf/forecast_vars_d01.txt}" ]]
[[ -s "$DA_COM_DIR/$cycle/ENKF/analysis_candidate.json" ]]
[[ -s "$DA_COM_DIR/$cycle/STATE/state_complete.json" ]]
array="${3-1-$FCST_SIZE}"

# Validate forecast member selections before Slurm submission.
"$WOFS_PYTHON" - "$array" "$FCST_SIZE" <<'PY'
import re
import sys

seen = set()

for part in sys.argv[1].split(","):
    match = re.fullmatch(
        r"([1-9][0-9]*)(?:-([1-9][0-9]*))?", part
    )

    if not match:
        sys.exit("Invalid forecast array item: " + repr(part))

    lo = int(match[1])
    hi = int(match[2] or match[1])

    if not lo <= hi <= int(sys.argv[2]):
        sys.exit("Invalid forecast range: " + part)

    members = range(lo, hi + 1)

    if seen.intersection(members):
        sys.exit("Repeated forecast member in " + part)

    seen.update(members)
PY
logs="$FCST_COM_DIR/logs/$cycle"
mkdir -p "$logs"
sbatch --parsable "${args[@]}" --array="$array" --export=ALL \
  --account="${DA_ACCOUNT:-wofs}" --partition="${DA_PARTITION:-u1-compute}" --qos="${DA_QOS:-debug}" \
  --output="$logs/%A_%a.out" --error="$logs/%A_%a.err" \
  "$HOMEwofs/workflow/shell/forecast/jwofs_wrf_forecast.sh" "$config" "$cycle"
