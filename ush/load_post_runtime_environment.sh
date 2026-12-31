# Check the installed modules from the private test directory.
source "$HOMEwofs/ush/activate_post_python.sh" --activate
export PYTHONPATH="$DATA/post" PYTHONNOUSERSITE=1 PYTHONUNBUFFERED=1
export OMP_MAX_ACTIVE_LEVELS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1 NUMEXPR_NUM_THREADS=1 KMP_WARNINGS=0
[[ $(command -v python) -ef "$POST_ENV/bin/python" ]]
[[ $(command -v ncks) -ef "$POST_ENV/bin/ncks" ]]
ncks --version
python - <<'PYCODE'
from pathlib import Path
from wofs.post import cape, summary_files
from wofs.scripts import run_post
for mod in (cape, summary_files, run_post):
    if not Path(mod.__file__).resolve().is_relative_to(Path.cwd() / 'wofs'):
        raise RuntimeError(mod.__file__)
if not callable(cape.dcapecalc3d) or not callable(summary_files.make_summary_file):
    raise RuntimeError("Invalid POST installation")
print("POST_RUNTIME_PASS", cape.__file__)
PYCODE
