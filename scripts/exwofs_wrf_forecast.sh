#!/usr/bin/env bash
set -euo pipefail
cd "$DATA"
"$HOMEwofs/ush/prepare_wrf_runtime.sh" "$MEMBER" "$ANALYSIS_DIR" "$BC_ROOT"
"$WOFS_PYTHON" "$HOMEwofs/ush/check_wrf_state.py" --type ic --file wrfinput_d01 --start "$WRF_START_TIME" --nx "$NLONS" --ny "$NLATS" --nz "$NLEVS"
"$WOFS_PYTHON" "$HOMEwofs/ush/check_wrf_state.py" --type bc --file wrfbdy_d01 --start "$WRF_START_TIME" --end "$WRF_END_TIME"
"$HOMEwofs/ush/run_wrf.sh"
"$WOFS_PYTHON" "$HOMEwofs/ush/publish_wrf_forecast.py"
echo EXWOFS_WRF_FORECAST_SUCCESS
