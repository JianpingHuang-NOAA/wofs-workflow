#!/usr/bin/env bash
# Build against the workflow-owned POST prefix.
set -eo pipefail
source "${HOMEwofs:?}/ush/activate_post_python.sh" --activate
set -u
src="${HOMEwofs:?}/sorc/POST"
pin=$(bash "$HOMEwofs/ush/post_pin.sh")
# Download POST if it is not here yet.
[[ -e "$src" ]] ||
    "$HOMEwofs/manage_externals/checkout_externals" POST
# Download the commit if this copy of POST does not have it yet.
git -C "$src" cat-file -e "$pin^{commit}" 2>/dev/null || git -C "$src" fetch origin
prefix="$HOMEwofs/sorc/.post-install"
mkdir -p "$prefix"
DATA=$(mktemp -d "$prefix/build.XXXXXXXX")
echo "POST_BUILD_DIR=$DATA"
mkdir "$DATA/post"
git -C "$src" archive "$pin" wofs workspace | tar -xf - -C "$DATA/post"
cd "$DATA/post"
export PYTHONDONTWRITEBYTECODE=1
export PYTHONNOUSERSITE=1 PYTHONPATH="$PWD"
python="${POST_ENV:?}/bin/python"
suffix=$("$python" -c 'import sysconfig; print(sysconfig.get_config_var("EXT_SUFFIX"))')
target="$PWD/wofs/post/cape$suffix"
[[ ! -e "$target" && ! -L "$target" ]] ||
    { echo "Use a fresh staging directory for CAPE" >&2; exit 1; }
build=$(mktemp -d "$DATA/cape_build.XXXXXXXX")
cp wofs/post/mod_rip_cape.{pyf,f} "$build/"
echo "POST_CAPE_BUILD $build"
(
    cd "$build"
    export FC="${POST_FC:-gfortran}" F77="${POST_FC:-gfortran}" F90="${POST_FC:-gfortran}"
    export CC="${POST_CC:-gcc}"
    command -v "$FC"
    command -v "$CC"
    "$python" -m numpy.f2py -c mod_rip_cape.pyf mod_rip_cape.f
    test -s "cape$suffix"
    cp "cape$suffix" "$target"
) > "$build/build.log" 2>&1
"$python" - "$target" <<'PY'
import sys
from pathlib import Path
from wofs.post import cape, summary_files
from wofs.scripts import run_post
for mod, expected in [(cape, Path(sys.argv[1])),
                      (summary_files, Path("wofs/post/summary_files.py")),
                      (run_post, Path("wofs/scripts/run_post.py"))]:
    if Path(mod.__file__).resolve() != expected.resolve():
        raise RuntimeError(f"Unexpected POST module {mod.__file__}")
if not callable(cape.dcapecalc3d) or not callable(summary_files.make_summary_file):
    raise RuntimeError("Missing CAPE or summary entry point")
print("POST_CAPE_IMPORT_PASS", cape.__file__)
print("POST_SUMMARY_IMPORT_PASS", summary_files.__file__)
print("POST_RUNTIME_PASS", run_post.__file__)
PY

printf '%s\n' "$pin" > "$DATA/post/POST_PIN"
"$python" -m wofs.scripts.run_post --help >/dev/null
"$python" -c "import sys; print(sys.prefix)" > "$DATA/post/POST_PREFIX"
ln -s "$DATA/post" "$DATA/current"
mv -Tf "$DATA/current" "$prefix/current"
echo "POST_INSTALL_PASS $DATA/post"
