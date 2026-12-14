#!/bin/bash
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=12
#SBATCH --mem=96G
#SBATCH --time=01:30:00
#SBATCH --output=rrfs_wps_%j.log
# Standalone acceptance run. Use the directory containing the CSP GEOGRID outputs.
set -eo pipefail
export HOMEwofs=$SLURM_SUBMIT_DIR
cd "$HOMEwofs"
source versions/build.ver
module use "$HOMEwofs/modulefiles"
module load ursa_wps
set -u
base=/scratch3/NCEPDEV/wofs/$USER/wofs-workflow-gsi-enkf-final
export EXECwofs=${WOFS_BASE:-$base}/exec
export WOFS_PYTHON=${PYTHON_BIN:-${WOFS_BASE:-$base}/python_env/bin/python3}
export USHwofs=$HOMEwofs/ush
export CDATE=2026121215 WPS_STAGE=IC WPS_IC_SOURCE=RRFSDAS WPS_REGIONS=CSP region=CSP
export MEMBER=1 MEM2=01 SENDCOM=YES METGRID_MPI_TASKS=12
root=/scratch3/NCEPDEV/stmp/$USER/rrfs_ic_trials
export RRFS_IC_DIR=${RRFS_IC_DIR:-$root/com/wofs.20261212/15/IC_PREP_RRFS}
export COMOUT=$root/wps_$SLURM_JOB_ID
export COMOUT_UNGRIB=$COMOUT/WPS/UNGRIB/IC/mem01
export COMOUT_METGRID=$COMOUT/CSP/WPS/IC/mem01
export WPS_CONFIG=$COMOUT/wps.yaml
domain=${1:?Pass the absolute CSP directory containing realtime.cfg.20261212.CSP and WPS/GEOGRID}
[[ $domain == /* && -s $domain/realtime.cfg.20261212.CSP && -f $domain/WPS/GEOGRID/GEOGRID_SUCCESS ]] || { echo "Missing matching CSP setup in $domain"; exit 1; }
mkdir "$COMOUT"
echo "Output $COMOUT"
mkdir -p "$COMOUT/CSP/WPS" "$COMOUT"/{ungrib,metgrid,real}
cp "$domain/realtime.cfg.20261212.CSP" "$COMOUT/CSP/"
ln -s "$domain/WPS/GEOGRID" "$COMOUT/CSP/WPS/GEOGRID"
"$WOFS_PYTHON" - "$EXECwofs" <<'PY'
import sys,os,yaml
from pathlib import Path
cfg=yaml.safe_load(Path('parm/wps/config.yaml').read_text())
for key in ('ungrib','metgrid'):
    cfg[key]['table_dir']='parm/wps/tables'
cfg['real']['static_dir']=str(Path(sys.argv[1]).parent/'fix/WRF/run')
Path(os.environ['WPS_CONFIG']).write_text(yaml.safe_dump(cfg))
PY
export DATA=$COMOUT/ungrib
bash scripts/exwofs_wps_ungrib.sh
export DATA=$COMOUT/metgrid
bash scripts/exwofs_wps_metgrid.sh
cd "$COMOUT/real"
"$WOFS_PYTHON" "$USHwofs/load_wps_real_config.py" --homewofs "$HOMEwofs" --comout "$COMOUT" \
    --cdate "$CDATE" --region CSP --stage IC --member 1 --wps-config "$WPS_CONFIG"
grep -Ei 'num_metgrid|e_vert|p_top_requested' namelist.input
echo RRFS_WPS_CSP_PRE_REAL_PASS
