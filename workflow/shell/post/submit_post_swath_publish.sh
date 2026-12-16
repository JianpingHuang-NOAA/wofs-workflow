#!/usr/bin/env bash
set -euo pipefail

export HOMEwofs=$(cd "$(dirname "$0")/../../.." && pwd -P)

cd "$HOMEwofs"

cycle=${1:?Initialization required}
root=${2:?Existing swath run directory required}

[[ $# -eq 2 ]]
[[ $cycle =~ ^[0-9]{10}(00|30)$ ]]
[[ $root == /* ]]

root=$(realpath -e "$root")

: "${POST_COM_DIR:?}"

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

test "$(cat "$root/post_installation.txt")" = "$POST_INSTALL"

test -s "$root/swath_inputs.json"
test -s "$root/swath_inventory.json"
test -s "$root/workflow_source.sha256"
test -s "$root/swath.id"

sha256sum --strict -c "$root/workflow_source.sha256"

cmp parm/post/run_config.yaml "$root/template.yaml"

run_job=$(cat "$root/swath.id")

[[ $run_job =~ ^[0-9]+$ ]]

test "$(sacct -X -n -P -j "$run_job" \
    --format=State,ExitCode)" = "COMPLETED|0:0"

grep -qx 'POST_SWATH_RUNTIME_PASS' \
    "$root/swath_$run_job.log"

job=$(sbatch --parsable \
    --account="${POST_SWATH_ACCOUNT:-${POST_ACCOUNT:-wofs}}" \
    --partition="${POST_SWATH_PARTITION:-${POST_PARTITION:-u1-compute}}" \
    --qos="${POST_SWATH_QOS:-${POST_QOS:-batch}}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${POST_SWATH_PUBLISH_CPUS:-1}" \
    --mem="${POST_SWATH_PUBLISH_MEM:-8G}" \
    --time="${POST_SWATH_PUBLISH_TIME:-00:15:00}" \
    --export=ALL \
    --chdir="$root" \
    --job-name=post_swath_pub \
    --output="$root/publish_%j.log" \
    --error="$root/publish_%j.err" \
    "$HOMEwofs/workflow/shell/post/jwofs_post_swath.sh" \
    "$cycle" "$root" publish)

job=${job%%;*}

echo "$job" > "$root/publish.$job.id"

echo "RUN=$root"
echo "PUBLISH_JOB=$job"
echo "POST_SWATH_STANDALONE_PUBLICATION_SUBMISSION_PASS"
