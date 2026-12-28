#!/bin/bash
#=======================================================================
# Script: submit_post.sh
#
# Purpose:
#   Submit the complete WoFS POST workflow for one forecast cycle.
#
# Usage:
#   submit_post.sh YYYYMMDDHHMM
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 1 ]] ||
    die "Usage: $0 YYYYMMDDHHMM"

cycle="$1"

[[ "$cycle" =~ ^[0-9]{10}(00|30)$ ]] ||
    die "Invalid forecast cycle: $cycle"

HOMEwofs=$(cd "$(dirname "$0")/.." && pwd -P)
export HOMEwofs

cd "$HOMEwofs"

: "${POST_WORK:?POST_WORK is required}"
: "${FCST_COM_DIR:?FCST_COM_DIR is required}"
: "${POST_COM_DIR:?POST_COM_DIR is required}"
: "${PLOT_GEO:?PLOT_GEO is required}"

export PLOT_GEO
test -s "$PLOT_GEO" || die "Missing GEOGRID file"

[[ "$POST_WORK" == /* ]]
[[ "$FCST_COM_DIR" == /* ]]
[[ "$POST_COM_DIR" == /* ]]

export SENDCOM="${SENDCOM:-YES}"
export KEEPDATA="${KEEPDATA:-NO}"

[[ "$SENDCOM" == YES ]] ||
    die "Unified POST processing requires SENDCOM=YES"

[[ "$KEEPDATA" == YES || "$KEEPDATA" == NO ]] ||
    die "Invalid KEEPDATA: $KEEPDATA"

if [[ -n ${POST_SWATH_PUBLISH:-} &&
      "$POST_SWATH_PUBLISH" != YES ]]; then
    die "Conflicting POST_SWATH_PUBLISH setting"
fi

unset POST_DEPENDENCY_JOB

controller="$HOMEwofs/tests"

#-----------------------------------------------------------------------
# 1. Validate forecast prerequisites.
#-----------------------------------------------------------------------

test -s "$FCST_COM_DIR/$cycle/forecast_complete.json" ||
    die "Missing forecast completion receipt"

for stage in summary swath web plotting; do
    test -x "$controller/submit_post_${stage}.sh"
done

mkdir -p "$POST_WORK" "$POST_COM_DIR"

#-----------------------------------------------------------------------
# 2. Prevent duplicate or conflicting submissions.
#-----------------------------------------------------------------------

exec 9>"$POST_WORK/.post_${cycle}.lock"

flock -n 9 ||
    die "Another submission is in progress for $cycle"

dest="$POST_COM_DIR/${cycle:0:8}/summary_files/${cycle:8:4}"

if [[ -e "$dest" || -L "$dest" ]]; then
    die "POST destination already exists: $dest"
fi

pointer="$POST_WORK/latest_post_$cycle.txt"

[[ ! -e "$pointer" && ! -L "$pointer" ]] ||
    die "Previous unified submission exists: $pointer"

root=$(mktemp -d "$POST_WORK/post.$cycle.XXXXXXXX")

printf '%s\n' "$root" > "$pointer"

printf '%s\n' "$cycle" > "$root/cycle.txt"
printf '%s\n' "$FCST_COM_DIR" > "$root/fcst_com_dir.txt"
printf '%s\n' "$POST_COM_DIR" > "$root/post_com_dir.txt"

echo "SUBMITTING" > "$root/status.txt"

trap 'echo SUBMISSION_FAILED > "$root/status.txt"' ERR

get_job_id() {

    local key="$1"
    local log="$2"
    local id

    id=$(awk -F= -v key="$key" \
        '$1 == key {print $2}' "$log")

    [[ "$id" =~ ^[0-9]+$ ]] ||
        die "Invalid $key in $log"

    printf '%s\n' "$id"
}

echo "=================================================="
echo "WOFS UNIFIED POST SUBMISSION"
echo "=================================================="
echo "Cycle:        $cycle"
echo "HOMEwofs:     $HOMEwofs"
echo "FCST_COM_DIR: $FCST_COM_DIR"
echo "POST_COM_DIR: $POST_COM_DIR"
echo "Run root:     $root"
echo "SENDCOM:      $SENDCOM"
echo "KEEPDATA:     $KEEPDATA"
echo "=================================================="

#-----------------------------------------------------------------------
# 3. Submit SUMMARY processing and publication.
#-----------------------------------------------------------------------

bash "$controller/submit_post_summary.sh" "$cycle" \
    | tee "$root/summary_submission.log"

summary_job=$(get_job_id SUMMARY_JOB \
    "$root/summary_submission.log")

printf '%s\n' "$summary_job" > "$root/summary.id"

#-----------------------------------------------------------------------
# 4. Submit SWATH after SUMMARY publication.
#-----------------------------------------------------------------------

POST_DEPENDENCY_JOB="$summary_job" \
    bash "$controller/submit_post_swath.sh" "$cycle" \
    | tee "$root/swath_submission.log"

swath_job=$(get_job_id SWATH_JOB \
    "$root/swath_submission.log")

printf '%s\n' "$swath_job" > "$root/swath.id"

#-----------------------------------------------------------------------
# 5. Submit WEB after SWATH publication.
#-----------------------------------------------------------------------

POST_DEPENDENCY_JOB="$swath_job" \
    bash "$controller/submit_post_web.sh" "$cycle" \
    | tee "$root/web_submission.log"

web_job=$(get_job_id WEB_JOB \
    "$root/web_submission.log")

printf '%s\n' "$web_job" > "$root/web.id"

#-----------------------------------------------------------------------
# 6. Submit PLOTTING independently of WEB.
#-----------------------------------------------------------------------

POST_DEPENDENCY_JOB="$swath_job" \
    bash "$controller/submit_post_plotting.sh" "$cycle" \
    | tee "$root/plotting_submission.log"

plotting_job=$(get_job_id PLOTTING_JOB \
    "$root/plotting_submission.log")

printf '%s\n' "$plotting_job" > "$root/plotting.id"

#-----------------------------------------------------------------------
# 7. Wait for both terminal POST jobs.
#-----------------------------------------------------------------------

final_result=$(sbatch \
    --parsable \
    --job-name=wofs_post_complete \
    --account=wofs \
    --partition=u1-compute \
    --qos=batch \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task=1 \
    --mem=1G \
    --time=00:05:00 \
    --dependency="afterok:${web_job}:${plotting_job}" \
    --kill-on-invalid-dep=yes \
    --output="$root/final_%j.log" \
    --error="$root/final_%j.err" \
    --wrap='echo WOFS_POST_ALL_STAGES_COMPLETE')

final_job="${final_result%%;*}"

[[ "$final_job" =~ ^[0-9]+$ ]] ||
    die "Invalid final job ID: $final_result"

printf '%s\n' "$final_job" > "$root/final.id"


#-----------------------------------------------------------------------
# 8. Record successful submission.
#-----------------------------------------------------------------------

printf 'STAGE\tJOB_ID\n' > "$root/jobs.tsv"

printf 'SUMMARY\t%s\n' "$summary_job" \
    >> "$root/jobs.tsv"

printf 'SWATH\t%s\n' "$swath_job" \
    >> "$root/jobs.tsv"

printf 'WEB\t%s\n' "$web_job" \
    >> "$root/jobs.tsv"

printf 'PLOTTING\t%s\n' "$plotting_job" \
    >> "$root/jobs.tsv"

printf 'FINAL\t%s\n' "$final_job" \
    >> "$root/jobs.tsv"

echo "SUBMITTED" > "$root/status.txt"

trap - ERR

echo
cat "$root/jobs.tsv"

echo "RUN=$root"
echo "PLOTTING_JOB=$plotting_job"
echo "FINAL_JOB=$final_job"
echo "POST_UNIFIED_SUBMISSION_PASS $cycle"
