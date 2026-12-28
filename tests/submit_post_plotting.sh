#!/bin/bash

set -euo pipefail

# Usage:
# submit_post_plotting.sh CYCLE

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 CYCLE" >&2
    exit 2
fi

export PLOT_CYCLE="$1"

if [[ ! "$PLOT_CYCLE" =~ ^[0-9]{10}(00|30)$ ]]; then
    echo "ERROR: Invalid plotting cycle: $PLOT_CYCLE" >&2
    exit 2
fi

: "${HOMEwofs:?ERROR: HOMEwofs is required}"
: "${POST_WORK:?ERROR: POST_WORK is required}"
: "${POST_COM_DIR:?ERROR: POST_COM_DIR is required}"
: "${PLOT_GEO:?ERROR: PLOT_GEO is required}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"
export POST_COM_DIR="$(realpath -e "$POST_COM_DIR")"
export PLOT_GEO="$(realpath -e "$PLOT_GEO")"

export PLOT_FAMILIES="${PLOT_FAMILIES:-domain,timestep,member,paintball,swath,severe,hourly,qpf}"

export SENDCOM="${SENDCOM:-NO}"
export KEEPDATA="${KEEPDATA:-YES}"

export PLOT_PHASE=run

export POST_INSTALL="$(realpath -e \
    "$HOMEwofs/sorc/.post-install/current")"

export WOFS_PYTHON="$HOMEwofs/python_env_post/bin/python"

export PYTHONPATH="$HOMEwofs/ush:$POST_INSTALL"

PLOT_LAUNCHER="$HOMEwofs/workflow/shell/post/jwofs_plotting.sh"

PDY="${PLOT_CYCLE:0:8}"
HHMM="${PLOT_CYCLE:8:4}"

INPUT_DIR="$POST_COM_DIR/$PDY/summary_files/$HHMM"

echo "===== PLOTTING SUBMISSION PREFLIGHT ====="

for f in \
    "$PLOT_LAUNCHER" \
    "$HOMEwofs/jobs/JWOFS_PLOTTING" \
    "$HOMEwofs/scripts/exwofs_plotting.sh" \
    "$HOMEwofs/ush/post_plotting.py" \
    "$HOMEwofs/ush/publish_post_plotting.py" \
    "$HOMEwofs/parm/post/run_config.yaml" \
    "$PLOT_GEO"
do
    if [[ ! -s "$f" ]]; then
        echo "ERROR: Missing required file: $f" >&2
        exit 1
    fi
done

test -x "$WOFS_PYTHON"

case "$SENDCOM" in
    YES|NO) ;;
    *)
        echo "ERROR: Invalid SENDCOM: $SENDCOM" >&2
        exit 2
        ;;
esac

case "$KEEPDATA" in
    YES|NO) ;;
    *)
        echo "ERROR: Invalid KEEPDATA: $KEEPDATA" >&2
        exit 2
        ;;
esac

# Lightweight preflight; full checksum verification
# is performed inside the plotting batch job.

"$WOFS_PYTHON" - <<'PY'
import post_plotting as p

p.validate_cycle(p.env("PLOT_CYCLE"))
p.validate_installation()

print("Plotting families:", p.selected_families())
print("SUBMISSION_PREFLIGHT_PASS")
PY

DEPENDENCY=()

if [[ -n "${POST_DEPENDENCY_JOB:-}" ]]; then

    if [[ ! "$POST_DEPENDENCY_JOB" =~ ^[0-9]+$ ]]; then
        echo "ERROR: Invalid dependency job ID" >&2
        exit 2
    fi

    DEPENDENCY=(
        "--dependency=afterok:$POST_DEPENDENCY_JOB"
    )

else

    for receipt in \
        summary_complete.json \
        swath_complete.json
    do
        if [[ ! -s "$INPUT_DIR/$receipt" ]]; then
            echo "ERROR: Missing receipt: $INPUT_DIR/$receipt" >&2
            exit 1
        fi
    done

fi

mkdir -p "$POST_WORK"

export POST_WORK="$(realpath -e "$POST_WORK")"

export PLOT_RUN_ROOT="$(mktemp -d \
    "$POST_WORK/plotting.${PLOT_CYCLE}.XXXXXXXX")"

mkdir -p "$PLOT_RUN_ROOT/logs"

echo "===== PLOTTING SUBMISSION SETTINGS ====="

echo "Cycle: $PLOT_CYCLE"
echo "HOMEwofs: $HOMEwofs"
echo "POST_INSTALL: $POST_INSTALL"
echo "POST_COM_DIR: $POST_COM_DIR"
echo "Input directory: $INPUT_DIR"
echo "GEOGRID: $PLOT_GEO"
echo "Run root: $PLOT_RUN_ROOT"
echo "Plot families: $PLOT_FAMILIES"
echo "SENDCOM: $SENDCOM"
echo "KEEPDATA: $KEEPDATA"
echo "Dependency: ${POST_DEPENDENCY_JOB:-none}"

git -C "$HOMEwofs" rev-parse HEAD \
    > "$PLOT_RUN_ROOT/workflow_commit.txt"

git -C "$HOMEwofs" status --short \
    > "$PLOT_RUN_ROOT/workflow_status.txt"

cp "$HOMEwofs/parm/post/run_config.yaml" \
    "$PLOT_RUN_ROOT/run_config.template.yaml"

cp "$POST_INSTALL/POST_PIN" \
    "$PLOT_RUN_ROOT/POST_PIN"

JOB_RESULT=$(sbatch \
    --parsable \
    --export=ALL \
    "${DEPENDENCY[@]}" \
    --output="$PLOT_RUN_ROOT/logs/plotting.%j.out" \
    --error="$PLOT_RUN_ROOT/logs/plotting.%j.err" \
    "$PLOT_LAUNCHER" \
    "$PLOT_CYCLE" \
    "$PLOT_RUN_ROOT" \
    run)

JOB_ID="${JOB_RESULT%%;*}"

if [[ ! "$JOB_ID" =~ ^[0-9]+$ ]]; then
    echo "ERROR: Unexpected sbatch result: $JOB_RESULT" >&2
    exit 1
fi

printf '%s\n' "$JOB_ID" \
    > "$PLOT_RUN_ROOT/job_id.txt"

printf '%s\n' "$PLOT_RUN_ROOT" \
    > "$POST_WORK/latest_plotting_${PLOT_CYCLE}.txt"

echo
echo "===== PLOTTING JOB SUBMITTED ====="

echo "Job ID: $JOB_ID"
echo "Run root: $PLOT_RUN_ROOT"
echo "Stdout: $PLOT_RUN_ROOT/logs/plotting.${JOB_ID}.out"
echo "Stderr: $PLOT_RUN_ROOT/logs/plotting.${JOB_ID}.err"

echo "PLOTTING_JOB=$JOB_ID"
echo "PLOTTING_SUBMISSION_PASS"
