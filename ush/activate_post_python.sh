# Source in a dedicated Bash process with errexit and Ursa modules.
source "${HOMEwofs:?}/versions/post.ver"
export POST_ENV="$HOMEwofs/python_env_post"
export PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1
unset PYTHONPATH PYTHONHOME
[[ ! -L "$POST_ENV" ]] || { echo "POST prefix cannot be a symlink" >&2; return 1; }
module purge
module use "$HOMEwofs/modulefiles"
module load ursa_post
source "$(conda info --base)/etc/profile.d/conda.sh"
if [[ ${1:-} != --bootstrap ]]; then
    conda activate "$POST_ENV"
    export WOFS_PYTHON="$POST_ENV/bin/python"
    [[ $(command -v python) -ef "$WOFS_PYTHON" ]]
    [[ $(command -v ncks) -ef "$POST_ENV/bin/ncks" ]]
fi
