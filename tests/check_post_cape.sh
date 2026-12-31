#!/usr/bin/env bash
# Run from an Ursa shell with modules available. No forecast inputs needed.
set -eo pipefail
: "${HOMEwofs:?}" "${POST_WORK:?}"
mkdir -p "$POST_WORK"
DATA=$(mktemp -d "$POST_WORK/cape_test.XXXXXXXX")
export DATA
echo "CAPE_TEST_DIR=$DATA"
ln -s "$HOMEwofs/sorc/.post-install/current" "$DATA/post"
cd "$DATA/post"
export PYTHONDONTWRITEBYTECODE=1
source "$HOMEwofs/ush/load_post_runtime_environment.sh"
echo POST_CAPE_PREFLIGHT_PASS
