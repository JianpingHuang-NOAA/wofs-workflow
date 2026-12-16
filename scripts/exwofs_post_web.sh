#!/bin/bash
set -eo pipefail

cycle=${1:?}
root=${2:?}

export PYTHONPATH="$POST_INSTALL"

test "$(command -v python)" -ef "$WOFS_PYTHON"

test "$(command -v ncks)" -ef "$POST_ENV/bin/ncks"

test "$(cat "$POST_INSTALL/POST_PIN")" = \
    "$(git -C "$HOMEwofs/sorc/POST" rev-parse HEAD)"

test "$(cat "$POST_INSTALL/POST_PREFIX")" = "$POST_ENV"

cd "$POST_INSTALL"

time python -m wofs.scripts.run_post \
    "$root/run_config.yaml" \
    --init "${cycle:8:4}" \
    --steps web \
    --nproc "${SLURM_CPUS_PER_TASK:-4}" \
    --ninit 1

test -f "$root/POST/${cycle:0:8}/flags/${cycle:8:4}/web_SUCCESS"

unset PYTHONPATH

"$WOFS_PYTHON" "$HOMEwofs/ush/post_web.py" \
    check "$cycle" "$root"

echo "POST_WEB_RUNTIME_PASS"

#-----------------------------------------------------------------------
# Publish validated products to COM.
#-----------------------------------------------------------------------

if [[ "${SENDCOM:?}" == YES ]]; then

    : "${POST_COM_DIR:?POST_COM_DIR is required}"

    (
        cd "$HOMEwofs"
        sha256sum --strict -c "$root/workflow_source.sha256"
    )

    test -s "$root/web_inputs.json"
    test -s "$root/web_inventory.json"

    "$WOFS_PYTHON" "$HOMEwofs/ush/publish_post_web.py" "$cycle" "$root"

    test -s "$POST_COM_DIR/${cycle:0:8}/summary_files/${cycle:8:4}/web_complete.json"

    echo "POST_WEB_INTEGRATED_PUBLICATION_PASS"

else

    echo "POST_WEB_PUBLICATION_DISABLED"

fi
