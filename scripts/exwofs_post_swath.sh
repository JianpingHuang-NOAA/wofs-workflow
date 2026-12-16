#!/usr/bin/env bash
set -eo pipefail

cycle=${1:?Initialization required}
root=${2:?Working directory required}

: "${HOMEwofs:?}"
: "${POST_INSTALL:?}"
: "${POST_ENV:?}"
: "${WOFS_PYTHON:?}"

export PYTHONPATH="$POST_INSTALL"

[[ $(command -v python) -ef "$WOFS_PYTHON" ]]
[[ $(command -v ncks) -ef "$POST_ENV/bin/ncks" ]]

test "$(cat "$POST_INSTALL/POST_PIN")" = \
    0f3321f5039b481103dc3c96220cd70ff011fb9c

test "$(cat "$POST_INSTALL/POST_PREFIX")" = "$POST_ENV"

cd "$POST_INSTALL"

echo "===== WoFS swath processing ====="
echo "CYCLE=$cycle"
echo "DATA=$root"
echo "POST_ENV=$POST_ENV"
echo "POST_INSTALL=$POST_INSTALL"

time python -m wofs.scripts.run_post \
    "$root/run_config.yaml" \
    --init "${cycle:8:4}" \
    --steps swt swath_30m swath_60m \
    --nproc "${SLURM_CPUS_PER_TASK:-8}" \
    --ninit 1

echo "POST_SWATH_DRIVER_PASS"

flags="$root/POST/${cycle:0:8}/flags/${cycle:8:4}"

for step in swt swath_30m swath_60m; do
    test -f "$flags/${step}_SUCCESS"
done

echo "POST_SWATH_FLAGS_PASS"

unset PYTHONPATH

"$WOFS_PYTHON" "$HOMEwofs/ush/post_swath.py" \
    check "$cycle" "$root"

echo "POST_SWATH_RUNTIME_PASS"
