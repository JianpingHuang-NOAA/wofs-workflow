#!/bin/bash
#=======================================================================
# Safely remove temporary POST products after successful publication.
# Preserve run metadata, inventories, configuration and Slurm logs.
#=======================================================================

set -euo pipefail

stage=${1:?POST stage required}
cycle=${2:?POST cycle required}
root=${3:?POST run directory required}

: "${POST_WORK:?POST_WORK is required}"
: "${POST_COM_DIR:?POST_COM_DIR is required}"

[[ "$stage" =~ ^(summary|swath|web|plotting)$ ]]
[[ "$cycle" =~ ^[0-9]{10}(00|30)$ ]]

if [[ "${SENDCOM:-NO}" != YES ||
      "${KEEPDATA:-YES}" != NO ]]; then
    echo "POST_DATA_RETAINED $stage $cycle"
    exit 0
fi

root=$(realpath -e "$root")
work=$(realpath -e "$POST_WORK")
com=$(realpath -e "$POST_COM_DIR")

# Require a dedicated mktemp run directory directly under POST_WORK.

[[ "$(dirname "$root")" == "$work" ]]
[[ "$(basename "$root")" =~ ^${stage}\.${cycle}\.[[:alnum:]]{8}$ ]]

# Never remove data inside COM or a directory containing COM.

[[ "$root" != "$com" ]]
[[ "$root/" != "$com/"* ]]
[[ "$com/" != "$root/"* ]]

if [[ "$stage" == plotting ]]; then
    receipt="$com/${cycle:0:8}/image_files/${cycle:8:4}/plotting_complete.json"
else
    receipt="$com/${cycle:0:8}/summary_files/${cycle:8:4}/${stage}_complete.json"
fi

test -s "$receipt"

# Only remove explicitly identified temporary directories.

if [[ "$stage" == plotting ]]; then
    [[ ! -L "$root/DATA" ]]
    [[ -d "$root/DATA" ]]
    [[ "$(realpath -e "$root/DATA")" == "$root/DATA" ]]
    targets=("$root/DATA/POST")
else
    targets=("$root/POST")
fi

if [[ "$stage" == summary ]]; then
    hours=6
    if [[ "$cycle" == *30 ]]; then
        hours=3
    fi

    for ((hour=0; hour<hours; hour++)); do
        targets+=("$root/hour$hour")
    done
fi

# Validate all targets before removing any.

for target in "${targets[@]}"; do

    [[ ! -L "$target" ]]

    if [[ -e "$target" ]]; then
        [[ -d "$target" ]]
        [[ "$(realpath -e "$target")" == "$target" ]]
    fi

done

cd "$root"

for target in "${targets[@]}"; do

    if [[ -d "$target" ]]; then
        echo "[CLEANUP] $target"
        rm -rf --one-file-system -- "$target"
    fi

done

echo "POST_DATA_CLEANUP_PASS $stage $cycle"
