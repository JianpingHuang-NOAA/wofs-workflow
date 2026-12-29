#!/bin/bash
set -euo pipefail

cycle=${1:?Usage: submit_post_web.sh YYYYMMDDHHMM}

[[ "$cycle" =~ ^[0-9]{12}$ ]]

: "${HOMEwofs:?}"

export SENDCOM="${SENDCOM:-YES}"
export KEEPDATA="${KEEPDATA:-NO}"

[[ "$SENDCOM" == YES || "$SENDCOM" == NO ]]
[[ "$KEEPDATA" == YES || "$KEEPDATA" == NO ]]

: "${POST_WORK:?}"
: "${POST_COM_DIR:?}"

export HOMEwofs=$(realpath -e "$HOMEwofs")

export POST_ENV="$HOMEwofs/python_env_post"
export WOFS_PYTHON="$POST_ENV/bin/python"

export POST_INSTALL=$(realpath -e \
    "$HOMEwofs/sorc/.post-install/current")

test -x "$WOFS_PYTHON"
test ! -L "$POST_ENV"

[[ $(cat "$POST_INSTALL/POST_PIN") == "$(bash "$HOMEwofs/ush/post_pin.sh")" ]] ||
    { echo "The POST version in Externals.cfg is not built. Run: bash sorc/build.sh --post" >&2; exit 1; }

test "$(cat "$POST_INSTALL/POST_PREFIX")" = "$POST_ENV"

[[ "$POST_WORK" = /* ]]
[[ "$POST_COM_DIR" = /* ]]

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
    test -s "$source_dir/swath_complete.json"

fi

# Do not propagate submission-only dependency settings.
unset POST_DEPENDENCY_JOB

mkdir -p "$POST_WORK"

root=$(mktemp -d "$POST_WORK/web.$cycle.XXXXXXXX")

cd "$HOMEwofs"

cp parm/post/run_config.yaml "$root/template.yaml"

git rev-parse HEAD > "$root/workflow_commit.txt"

cat "$POST_INSTALL/POST_PIN" \
    > "$root/post_external_commit.txt"

printf '%s\n' "$POST_INSTALL" > "$root/post_installation.txt"

sha256sum \
    ush/cleanup_post_data.sh \
    jobs/JWOFS_POST_WEB \
    scripts/exwofs_post_web.sh \
    ush/post_web.py \
    ush/publish_post_web.py \
    ush/post_swath.py \
    workflow/shell/post/jwofs_post_web.sh \
    parm/post/run_config.yaml \
    ush/activate_post_python.sh \
    modulefiles/ursa_post.lua \
    versions/post.ver \
    > "$root/workflow_source.sha256"

job=$(sbatch --parsable \
    "${dependency_flags[@]}" \
    --account="${POST_WEB_ACCOUNT:-wofs}" \
    --partition="${POST_WEB_PARTITION:-u1-compute}" \
    --qos="${POST_WEB_QOS:-batch}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${POST_WEB_CPUS:-16}" \
    --mem="${POST_WEB_MEM:-128G}" \
    --time="${POST_WEB_TIME:-01:00:00}" \
    --job-name=post_web \
    --export=ALL \
    --chdir="$root" \
    --output="$root/web_%j.log" \
    --error="$root/web_%j.err" \
    "$HOMEwofs/workflow/shell/post/jwofs_post_web.sh" \
    "$cycle" "$root")

job=${job%%;*}

printf '%s\n' "$job" > "$root/web.id"

printf '%s\n' "$root" \
    > "$POST_WORK/latest_web_$cycle.txt"

echo "RUN=$root"
echo "WEB_JOB=$job"
echo "POST_WEB_SUBMISSION_PASS"
