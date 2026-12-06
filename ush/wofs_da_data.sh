#!/bin/bash
# Shared DA working-directory retention policy. Explicit data_keep wins.
wofs_da_data_policy() {
    local keep="${data_keep:-${KEEPDATA:-NO}}"
    case "${keep,,}" in
        yes) export data_keep=yes KEEPDATA=YES ;;
        no)  export data_keep=no KEEPDATA=NO ;;
        *) echo "[ERROR] data_keep must be yes or no" >&2; return 1 ;;
    esac
}

# Call only after successful COM publication. Failed jobs retain DATA.
wofs_da_data_finish() {
    : "${DATA:?}" "${DATAROOT:?}"
    local root work
    root="$(realpath -e -- "$DATAROOT")" || return 1
    work="$(realpath -e -- "$DATA")" || return 1
    [[ "$work" == "$root/"* && "$(basename "$work")" == job.* ]] || {
        echo "[ERROR] Unsafe DATA cleanup path: $work" >&2; return 1;
    }
    if [[ "$data_keep" == no ]]; then
        cd "$(dirname "$work")" || return 1
        rm -rf -- "$work" || return 1
    else
        echo "[INFO] DATA retained: $work"
    fi
}
