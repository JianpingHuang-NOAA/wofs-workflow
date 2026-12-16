#!/usr/bin/env bash
set -euo pipefail

export HOMEwofs=$(cd "$(dirname "$0")/../../.." && pwd -P)

cd "$HOMEwofs"

cycle=${1:?Usage: submit_post_swath.sh YYYYMMDDHHMM}

[[ $# -eq 1 ]]
[[ $cycle =~ ^[0-9]{10}(00|30)$ ]]

publish=${POST_SWATH_PUBLISH:-NO}

[[ $publish == YES || $publish == NO ]] || {
    echo "POST_SWATH_PUBLISH must be YES or NO" >&2
    exit 2
}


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

test "$(cat "$POST_INSTALL/POST_PIN")" = \
    0f3321f5039b481103dc3c96220cd70ff011fb9c

source_dir="$POST_COM_DIR/${cycle:0:8}/summary_files/${cycle:8:4}"

test -s "$source_dir/summary_complete.json"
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
    ush/post_swath.py \
    jobs/JWOFS_POST_SWATH \
    scripts/exwofs_post_swath.sh \
    workflow/shell/post/jwofs_post_swath.sh \
    workflow/shell/post/submit_post_swath.sh \
    parm/post/run_config.yaml \
    workflow/shell/post/submit_post_swath_publish.sh \
    ush/activate_post_python.sh \
    modulefiles/ursa_post.lua \
    versions/post.ver \
    > "$root/workflow_source.sha256"

echo "RUN=$root"

job=$(sbatch --parsable \
    --account="${POST_SWATH_ACCOUNT:-${POST_ACCOUNT:-wofs}}" \
    --partition="${POST_SWATH_PARTITION:-${POST_PARTITION:-u1-compute}}" \
    --qos="${POST_SWATH_QOS:-${POST_QOS:-batch}}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${POST_SWATH_CPUS:-8}" \
    --mem="${POST_SWATH_MEM:-32G}" \
    --time="${POST_SWATH_TIME:-00:15:00}" \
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
if [[ $publish == YES ]]; then

    pub=$(sbatch --parsable \
        --account="${POST_SWATH_ACCOUNT:-${POST_ACCOUNT:-wofs}}" \
        --partition="${POST_SWATH_PARTITION:-${POST_PARTITION:-u1-compute}}" \
        --qos="${POST_SWATH_QOS:-${POST_QOS:-batch}}" \
        --nodes=1 \
        --ntasks=1 \
        --cpus-per-task="${POST_SWATH_PUBLISH_CPUS:-1}" \
        --mem="${POST_SWATH_PUBLISH_MEM:-8G}" \
        --time="${POST_SWATH_PUBLISH_TIME:-00:15:00}" \
        --dependency="afterok:$job" \
        --kill-on-invalid-dep=yes \
        --export=ALL \
        --chdir="$root" \
        --job-name=post_swath_pub \
        --output="$root/publish_%j.log" \
        --error="$root/publish_%j.err" \
        "$HOMEwofs/workflow/shell/post/jwofs_post_swath.sh" \
        "$cycle" "$root" publish)

    pub=${pub%%;*}

    echo "$pub" > "$root/publish.id"

    echo "PUBLISH_JOB=$pub"

else

    echo "POST_SWATH_PUBLICATION_DISABLED"

fi

echo "POST_SWATH_SUBMISSION_PASS"
