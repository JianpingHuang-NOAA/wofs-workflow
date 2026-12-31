#!/usr/bin/env bash
set -euo pipefail
export HOMEwofs=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$HOMEwofs"
cycle=${1:?Usage: submit_post_summary.sh YYYYMMDDHHMM}
[[ $cycle =~ ^[0-9]{10}(00|30)$ ]] || exit 2
hours=6
if [[ $cycle == *30 ]]; then hours=3; fi

export SENDCOM="${SENDCOM:-YES}"
export KEEPDATA="${KEEPDATA:-NO}"

[[ "$SENDCOM" == YES || "$SENDCOM" == NO ]]
[[ "$KEEPDATA" == YES || "$KEEPDATA" == NO ]]

: "${POST_WORK:?}" "${FCST_COM_DIR:?}"
if [[ "$SENDCOM" == YES ]]; then
    : "${POST_COM_DIR:?}"
fi
[[ $POST_WORK == /* && $FCST_COM_DIR == /* ]]
if [[ -n ${POST_COM_DIR:-} ]]; then [[ $POST_COM_DIR == /* ]]; fi
export POST_ENV="$HOMEwofs/python_env_post"
export WOFS_PYTHON="$POST_ENV/bin/python"
[[ ! -L "$POST_ENV" ]]
POST_INSTALL=$(realpath -e sorc/.post-install/current)
export POST_INSTALL
[[ $(cat "$POST_INSTALL/POST_PREFIX") == "$POST_ENV" ]] || { echo "Run sorc/install_post_python.sh" >&2; exit 1; }
test -x "$POST_ENV/bin/python"
test -x "$WOFS_PYTHON"
test -s "$FCST_COM_DIR/$cycle/forecast_complete.json"
test -s parm/post/run_config.yaml
[[ $(cat "$POST_INSTALL/POST_PIN") == "$(bash "$HOMEwofs/ush/post_pin.sh")" ]] ||
    { echo "The POST version in Externals.cfg is not built. Run: bash sorc/build.sh --post" >&2; exit 1; }
export POST_REFERENCE=${POST_REFERENCE-}
if [[ -n $POST_REFERENCE && $POST_REFERENCE != off ]]; then
    test -s "$POST_REFERENCE/wofs_ALL_00_${cycle:0:8}_${cycle:8}_${cycle:8}.nc" ||
        { echo "Check reference $POST_REFERENCE or set POST_REFERENCE=off" >&2; exit 1; }
fi
mkdir -p "$POST_WORK"
root=$(mktemp -d "$POST_WORK/summary.$cycle.XXXXXXXX")
echo "RUN=$root"
cp parm/post/run_config.yaml "$root/template.yaml"
flags=(--parsable --account="${POST_ACCOUNT:-wofs}" --partition="${POST_PARTITION:-u1-compute}" --qos="${POST_QOS:-batch}" --nodes=1 --ntasks=1 --export=ALL --chdir="$root")
submit_stage() {
    local phase=$1 id
    shift
    id=$(sbatch "${flags[@]}" --job-name="post_$phase" --output="$root/${phase}_%A_%a.log" --error="$root/${phase}_%A_%a.err" "$@" workflow/shell/post/jwofs_post_summary.sh "$phase" "$cycle" "$root") || return 1
    echo "${id%%;*}" | tee "$root/$phase.id"
}
array=$(submit_stage hour --array=0-$((hours-1)) --cpus-per-task="${POST_CPUS:-16}" --mem="${POST_MEM:-192G}" --time="${POST_TIME:-00:30:00}")
echo "ARRAY=$array"
summary=$(submit_stage summary \
    --dependency=afterok:$array \
    --kill-on-invalid-dep=yes \
    --cpus-per-task=1 \
    --mem="${POST_SUMMARY_MEM:-24G}" \
    --time="${POST_SUMMARY_TIME:-01:00:00}")

echo "SUMMARY_JOB=$summary"
echo "$root" > "$POST_WORK/latest_summary_$cycle.txt"
