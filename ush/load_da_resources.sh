#!/bin/bash

# CENTRAL_DA_RESOURCES_V1
#
# Populate DA_SBATCH_ARGS from persistent runtime configuration.

load_da_resources() {

    local config="$1"
    local stage="$2"
    local arguments

    arguments="$(
        "$WOFS_PYTHON" \
            "$HOMEwofs/ush/da_resource_config.py" \
            "$config" "$stage"
    )" || return 1

    [[ -n "$arguments" ]] || return 1

    mapfile -t DA_SBATCH_ARGS <<< "$arguments"
}
