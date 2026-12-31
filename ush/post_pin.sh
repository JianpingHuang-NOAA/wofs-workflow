#!/usr/bin/env bash
# Print the POST commit set in Externals.cfg.
set -euo pipefail

home=$(cd "$(dirname "$0")/.." && pwd -P)

pin=$(awk '
    /^\[POST\]/ { active=1; next }
    /^\[/ { active=0 }
    active && /^hash[[:space:]]*=/ { print $3 }
' "$home/Externals.cfg")

[[ "$pin" =~ ^[0-9a-f]{40}$ ]] ||
    { echo "[ERROR] The POST hash in Externals.cfg must be a full 40-character commit" >&2; exit 1; }

echo "$pin"
