#!/usr/bin/env bash
set -euo pipefail

export HOMEwofs=$(cd "$(dirname "$0")/.." && pwd -P)

cd "$HOMEwofs"

cycle=${1:?Usage: submit_post_swath.sh YYYYMMDDHHMM}

[[ $# -eq 1 ]]
[[ $cycle =~ ^[0-9]{10}(00|30)$ ]]


# Retain compatibility with the previous publication option.

if [[ -n ${POST_SWATH_PUBLISH:-} ]]; then
    if [[ -n ${SENDCOM:-} &&
          "$SENDCOM" != "$POST_SWATH_PUBLISH" ]]; then
        echo "[ERROR] Conflicting publication options" >&2
        exit 2
    fi
    export SENDCOM="$POST_SWATH_PUBLISH"
fi

export SENDCOM="${SENDCOM:-YES}"
export KEEPDATA="${KEEPDATA:-NO}"

[[ "$SENDCOM" == YES || "$SENDCOM" == NO ]]
[[ "$KEEPDATA" == YES || "$KEEPDATA" == NO ]]

: "${POST_WORK:?}"
: "${POST_COM_DIR:?}"

[[ $POST_WORK == /* ]]
[[ $POST_COM_DIR == /* ]]

export POST_ENV="$HOMEwofs/python_env_post"
export WOFS_PYTHON="$POST_ENV/bin/python"

[[ ! -L "$POST_ENV" ]]
test -x "$WOFS_PYTHON"

POST_INSTALL=$(realpath -e sorc/.post-install/current)
export POST_INSTALL

test "$(cat "$POST_INSTALL/POST_PREFIX")" = "$POST_ENV"

[[ $(cat "$POST_INSTALL/POST_PIN") == "$(bash "$HOMEwofs/ush/post_pin.sh")" ]] ||
    { echo "The POST version in Externals.cfg is not built. Run: bash sorc/build.sh --post" >&2; exit 1; }

source_dir="$POST_COM_DIR/${cycle:0:8}/summary_files/${cycle:8:4}"

dependency_flags=()

if [[ -n ${POST_DEPENDENCY_JOB:-} ]]; then

    [[ "$POST_DEPENDENCY_JOB" =~ ^[0-9]+$ ]]

    [[ "$SENDCOM" == YES ]]

    dependency_flags=(
        "--dependency=afterok:$POST_DEPENDENCY_JOB"
        "--kill-on-invalid-dep=yes"
    )

    echo "UPSTREAM_JOB=$POST_DEPENDENCY_JOB"

else

    test -s "$source_dir/summary_complete.json"

fi

# Do not propagate submission-only dependency settings.
unset POST_DEPENDENCY_JOB
test -s parm/post/run_config.yaml

mkdir -p "$POST_WORK"

root=$(mktemp -d "$POST_WORK/swath.$cycle.XXXXXXXX")

cp parm/post/run_config.yaml "$root/template.yaml"

git rev-parse HEAD > "$root/workflow_commit.txt"

cat "$POST_INSTALL/POST_PIN" \
    > "$root/post_external_commit.txt"

printf '%s\n' "$POST_INSTALL" \
    > "$root/post_installation.txt"

sha256sum \
    ush/cleanup_post_data.sh \
    ush/post_swath.py \
    jobs/JWOFS_POST_SWATH \
    scripts/exwofs_post_swath.sh \
    workflow/shell/post/jwofs_post_swath.sh \
    parm/post/run_config.yaml \
    ush/activate_post_python.sh \
    modulefiles/ursa_post.lua \
    versions/post.ver \
    > "$root/workflow_source.sha256"

echo "RUN=$root"

job=$(sbatch --parsable \
    "${dependency_flags[@]}" \
    --account="${POST_SWATH_ACCOUNT:-${POST_ACCOUNT:-wofs}}" \
    --partition="${POST_SWATH_PARTITION:-${POST_PARTITION:-u1-compute}}" \
    --qos="${POST_SWATH_QOS:-${POST_QOS:-batch}}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${POST_SWATH_CPUS:-8}" \
    --mem="${POST_SWATH_MEM:-32G}" \
    --time="${POST_SWATH_TIME:-00:30:00}" \
    --export=ALL \
    --chdir="$root" \
    --job-name=post_swath \
    --output="$root/swath_%j.log" \
    --error="$root/swath_%j.err" \
    "$HOMEwofs/workflow/shell/post/jwofs_post_swath.sh" \
    "$cycle" "$root")

job=${job%%;*}

echo "$job" > "$root/swath.id"

echo "$root" > "$POST_WORK/latest_swath_$cycle.txt"

echo "SWATH_JOB=$job"
echo "POST_SWATH_SUBMISSION_PASS"
