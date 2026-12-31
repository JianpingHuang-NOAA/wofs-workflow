#!/usr/bin/env bash
set -eo pipefail
export PYTHONPATH="$POST_INSTALL"
[[ $(command -v python) -ef "$POST_ENV/bin/python" ]]
[[ $(command -v ncks) -ef "$POST_ENV/bin/ncks" ]]
python "$HOMEwofs/ush/post_summary.py" run "$1" "$2"
unset PYTHONPATH
"$WOFS_PYTHON" "$HOMEwofs/ush/post_summary.py" check "$1" "$2"
