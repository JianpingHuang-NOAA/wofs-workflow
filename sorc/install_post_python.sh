#!/usr/bin/env bash
# Install or validate the workflow-owned WoFS POST environment.
set -eo pipefail

HOMEwofs=$(cd "$(dirname "$0")/.." && pwd -P)
export HOMEwofs

mode=${1:---install}

usage() {
    cat <<USAGE
Usage: $0 [--install|--check|--help]

  --install  Create or validate and reuse the POST installation.
  --check    Validate the existing installation without changes.
  --help     Display this message.

Default: --install

Existing environments are never automatically updated.
USAGE
}

[[ $# -le 1 ]] || { usage >&2; exit 2; }

case "$mode" in
    --help|-h)
        usage
        exit 0
        ;;
    --install|--check)
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac

die() {
    echo "POST ERROR: $*" >&2
    exit 1
}

source "$HOMEwofs/ush/activate_post_python.sh" --bootstrap

lock="$HOMEwofs/sorc/requirements_post_ursa_linux64.lock"
src="$HOMEwofs/sorc/POST"
pin=0f3321f5039b481103dc3c96220cd70ff011fb9c

[[ -s "$lock" ]] || die "Missing Conda lock file: $lock"

[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] ||
    die "The Ursa lock file requires Linux x86_64."

[[ $(git -C "$src" rev-parse HEAD) == "$pin" ]] ||
    die "Incorrect external POST source revision."

created=NO

if [[ -e "$POST_ENV" ]]; then

    [[ -f "$POST_ENV/conda-meta/history" ]] ||
        die "Invalid existing prefix: $POST_ENV"

    echo "POST_ENV_REUSE $POST_ENV"

else

    [[ "$mode" == --install ]] ||
        die "POST environment does not exist."

    echo "POST_ENV_CREATE $POST_ENV"

    conda create --yes \
        --prefix "$POST_ENV" \
        --file "$lock"

    created=YES

fi

conda activate "$POST_ENV"
export WOFS_PYTHON="$POST_ENV/bin/python"

[[ $(command -v python) -ef "$WOFS_PYTHON" ]] ||
    die "Incorrect Python executable."

# Preserve reference-compatible CTT behavior.
"$WOFS_PYTHON" - <<'PY'
import importlib.util

if importlib.util.find_spec("wrf") is not None:
    raise SystemExit("WRF-Python is not permitted in POST.")

print("POST_NO_WRF_PYTHON_PASS")
PY

if [[ "$created" == YES ]]; then

    # MontePython requires cv2 during metadata generation.
    "$WOFS_PYTHON" -m pip --isolated install --no-deps \
        opencv-python-headless==4.8.1.78 \
        numba-kdtree==0.6.0 \
        pysolar==0.13

    "$WOFS_PYTHON" - <<'PY'
import cv2, numba_kdtree, pysolar
import pint, metpy, metpy.calc
print("POST_PREREQUISITES_PASS")
PY

    sha=f412b34fdf1281d725f270d08c559b152d2bc398
    url=https://github.com/NOAA-National-Severe-Storms-Laboratory/frdd-monte-python.git

    "$WOFS_PYTHON" -m pip --isolated install \
        --no-build-isolation --no-deps \
        "monte-python @ git+$url@$sha"

fi

# Validate both new and existing environments.
"$WOFS_PYTHON" "$HOMEwofs/tests/check_post_python.py"
"$WOFS_PYTHON" -m pip check

# Record inventories only when creating a new environment.
if [[ "$created" == YES ]]; then
    conda list -p "$POST_ENV" --explicit \
        > "$POST_ENV/explicit-linux-64.txt"

    "$WOFS_PYTHON" -m pip freeze \
        > "$POST_ENV/pip-freeze.txt"
fi

current="$HOMEwofs/sorc/.post-install/current"

if [[ -e "$current" || -L "$current" ]]; then

    echo "POST_BUILD_REUSE $current"

else

    [[ "$mode" == --install ]] ||
        die "Compiled POST installation does not exist."

    bash "$HOMEwofs/sorc/build_post_ursa.sh"

fi

# Verify the installed source and Python prefix.
installed=$(realpath -e "$current")

[[ "$installed" == "$HOMEwofs/sorc/.post-install/"* ]] ||
    die "POST installation is outside the workflow."

[[ $(cat "$installed/POST_PIN") == "$pin" ]] ||
    die "Incorrect installed POST source revision."

[[ $(cat "$installed/POST_PREFIX") == "$POST_ENV" ]] ||
    die "Incorrect installed POST Python prefix."

# Validate CAPE and the summary runtime without forecast inputs.
(
    cd "$installed"

    export PYTHONPATH="$installed"

    "$WOFS_PYTHON" - <<'PY'
from pathlib import Path
from wofs.post import cape, summary_files
from wofs.scripts import run_post

root = Path.cwd().resolve()

for mod in (cape, summary_files, run_post):
    path = Path(mod.__file__).resolve()
    if not path.is_relative_to(root):
        raise RuntimeError(f"Unexpected POST module: {path}")
    print("POST_MODULE_PASS", path)

assert callable(cape.dcapecalc3d)
assert callable(summary_files.make_summary_file)

print("POST_CAPE_PREFLIGHT_PASS")
PY

    "$WOFS_PYTHON" -m wofs.scripts.run_post --help >/dev/null
)

echo "POST_INSTALLATION_PASS $POST_ENV"
