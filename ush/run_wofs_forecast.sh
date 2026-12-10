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
array="${3:-1-$FCST_SIZE}"
[[ "$array" =~ ^[0-9,-]+$ ]]
logs="$FCST_COM_DIR/logs/$cycle"
mkdir -p "$logs"
sbatch --parsable "${args[@]}" --array="$array" --export=ALL \
  --account="${DA_ACCOUNT:-wofs}" --partition="${DA_PARTITION:-u1-compute}" --qos="${DA_QOS:-debug}" \
  --output="$logs/%A_%a.out" --error="$logs/%A_%a.err" \
  "$HOMEwofs/workflow/shell/forecast/jwofs_wrf_forecast.sh" "$config" "$cycle"
