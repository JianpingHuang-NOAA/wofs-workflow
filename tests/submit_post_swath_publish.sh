#!/bin/bash
#=======================================================================
# Script: submit_post_swath_publish.sh
#
# Purpose:
#   Recover publication of previously validated SWATH products.
#
# Usage:
#   submit_post_swath_publish.sh YYYYMMDDHHMM RUN_ROOT
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 2 ]] ||
    die "Usage: $0 YYYYMMDDHHMM RUN_ROOT"

export HOMEwofs
HOMEwofs=$(cd "$(dirname "$0")/.." && pwd -P)

cd "$HOMEwofs"

cycle="$1"
root="$2"

[[ "$cycle" =~ ^[0-9]{10}(00|30)$ ]] ||
    die "Invalid cycle: $cycle"

[[ "$root" == /* ]] ||
    die "RUN_ROOT must be an absolute path"

root=$(realpath -e "$root")

: "${POST_COM_DIR:?POST_COM_DIR is required}"
: "${POST_WORK:?POST_WORK is required}"

[[ "$POST_COM_DIR" == /* ]]
[[ "$POST_WORK" == /* ]]

[[ "$(dirname "$root")" == "$(realpath -e "$POST_WORK")" ]] ||
    die "Run directory is outside POST_WORK"

[[ "$(basename "$root")" =~ ^swath\.${cycle}\.[[:alnum:]]{8}$ ]] ||
    die "Unexpected run directory: $root"

export SENDCOM="${SENDCOM:-YES}"
export KEEPDATA="${KEEPDATA:-NO}"

[[ "$SENDCOM" == YES ]] ||
    die "Recovery publication requires SENDCOM=YES"

[[ "$KEEPDATA" == YES || "$KEEPDATA" == NO ]] ||
    die "Invalid KEEPDATA: $KEEPDATA"

#-----------------------------------------------------------------------
# 1. Configure and validate the POST environment.
#-----------------------------------------------------------------------

export POST_ENV="$HOMEwofs/python_env_post"
export WOFS_PYTHON="$POST_ENV/bin/python"

[[ ! -L "$POST_ENV" ]]
test -x "$WOFS_PYTHON"

POST_INSTALL=$(realpath -e sorc/.post-install/current)
export POST_INSTALL

test "$(cat "$POST_INSTALL/POST_PREFIX")" = "$POST_ENV"

test "$(cat "$POST_INSTALL/POST_PIN")" = \
    0f3321f5039b481103dc3c96220cd70ff011fb9c

test "$(cat "$root/post_installation.txt")" = "$POST_INSTALL"

#-----------------------------------------------------------------------
# 2. Validate existing generation products and source manifest.
#-----------------------------------------------------------------------

test -s "$root/swath_inputs.json"
test -s "$root/swath_inventory.json"
test -s "$root/workflow_source.sha256"
test -s "$root/swath.id"

sha256sum --strict -c "$root/workflow_source.sha256"

cmp parm/post/run_config.yaml "$root/template.yaml"

test -d "$root/POST" ||
    die "Temporary products are no longer available"

run_job=$(cat "$root/swath.id")

[[ "$run_job" =~ ^[0-9]+$ ]] ||
    die "Invalid original generation job ID"

#-----------------------------------------------------------------------
# 3. Confirm that generation finished and the job is inactive.
#-----------------------------------------------------------------------

active=$(squeue -h -j "$run_job" -o '%i')

[[ -z "$active" ]] ||
    die "Original generation job is still active: $run_job"

record=$(sacct -X -n -P -j "$run_job" \
    --format=State,ExitCode)

[[ -n "$record" && "$record" != *$'\n'* ]] ||
    die "Missing or ambiguous Slurm accounting record"

state=${record%%|*}
state=${state%% *}
state=${state%+}

case "$state" in
    COMPLETED|FAILED|TIMEOUT|CANCELLED|NODE_FAIL|OUT_OF_MEMORY)
        ;;
    *)
        die "Recovery not permitted for Slurm state: $state"
        ;;
esac

grep -qx 'POST_SWATH_RUNTIME_PASS' \
    "$root/swath_$run_job.log" ||
    die "Original generation did not pass runtime validation"

#-----------------------------------------------------------------------
# 4. Prevent duplicate recovery submissions.
#-----------------------------------------------------------------------

exec 9>"$root/.recovery_submission.lock"

flock -n 9 ||
    die "Another recovery submission is in progress"

shopt -s nullglob

for idfile in "$root"/publish*.id; do

    previous=$(cat "$idfile")

    [[ "$previous" =~ ^[0-9]+$ ]] ||
        die "Invalid recovery job ID: $idfile"

    active=$(squeue -h -j "$previous" -o '%i')

    [[ -z "$active" ]] ||
        die "Publication job is already active: $previous"

done

shopt -u nullglob

#-----------------------------------------------------------------------
# 5. Submit publication through the standard POST launcher.
#-----------------------------------------------------------------------

echo "=================================================="
echo "WOFS POST SWATH PUBLICATION RECOVERY"
echo "=================================================="
echo "Cycle:          $cycle"
echo "Run root:       $root"
echo "Original job:   $run_job"
echo "Original state: $state"
echo "SENDCOM:        $SENDCOM"
echo "KEEPDATA:       $KEEPDATA"
echo "=================================================="

job=$(sbatch --parsable \
    --account="${POST_SWATH_ACCOUNT:-${POST_ACCOUNT:-wofs}}" \
    --partition="${POST_SWATH_PARTITION:-${POST_PARTITION:-u1-compute}}" \
    --qos="${POST_SWATH_QOS:-${POST_QOS:-batch}}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${POST_SWATH_PUBLISH_CPUS:-1}" \
    --mem="${POST_SWATH_PUBLISH_MEM:-16G}" \
    --time="${POST_SWATH_PUBLISH_TIME:-00:30:00}" \
    --export=ALL \
    --chdir="$root" \
    --job-name=post_swath_pub \
    --output="$root/publish_%j.log" \
    --error="$root/publish_%j.err" \
    "$HOMEwofs/workflow/shell/post/jwofs_post_swath.sh" \
    "$cycle" "$root" publish)

job=${job%%;*}

[[ "$job" =~ ^[0-9]+$ ]] ||
    die "Invalid submitted publication job ID"

printf '%s\n' "$job" > "$root/publish.$job.id"

echo "RUN=$root"
echo "PUBLISH_JOB=$job"
echo "POST_SWATH_STANDALONE_PUBLICATION_SUBMISSION_PASS"
