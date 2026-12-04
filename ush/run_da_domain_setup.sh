#!/bin/bash
#=======================================================================
# Step 16.12.6
# Generate centralized DOMAIN_SETUP configurations for DA.
#
# Domains: CSP, SE, NGP
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

export HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

cd "$HOMEwofs"

export CDATE="${CDATE:-2026110215}"
export PDY="${CDATE:0:8}"
export cyc="${CDATE:8:2}"

export DATAROOT="${DATAROOT:-/scratch3/NCEPDEV/stmp/$USER}"

export COMROOT="${COMROOT:-$DATAROOT/com/wofs/v1.0}"

export DA_OBS_COMROOT="${DA_OBS_COMROOT:-$COMROOT}"

export DOMAIN_SETUP_CONFIG="${DOMAIN_SETUP_CONFIG:-$HOMEwofs/parm/domain_setup/config.yaml}"

export SENDCOM=YES
export KEEPDATA=NO

DOMAINS=(CSP SE NGP)

#-----------------------------------------------------------------------
# 1. Confirm source integration is complete.
#-----------------------------------------------------------------------

for file in \
    scripts/exwofs_da_cycling.sh \
    jobs/JWOFS_WRF_CYCLING \
    workflow/shell/da/submit_da_cycling.sh
do
    grep -qF '# CENTRAL_DA_RUNTIME_CONSUMERS_V1' "$file" || {
        echo "[ERROR] Step 16.12.5 incomplete: $file"
        exit 1
    }
done

[[ -s "$DOMAIN_SETUP_CONFIG" ]] || {
    echo "[ERROR] Missing DOMAIN_SETUP configuration"
    exit 1
}

#-----------------------------------------------------------------------
# 2. Preserve existing DOMAIN_SETUP products.
#-----------------------------------------------------------------------

BACKUP="$HOMEwofs/staging/domain_setup_backup.$(date +%Y%m%d_%H%M%S_%N)"

mkdir -p "$BACKUP"

for domain in "${DOMAINS[@]}"; do

    COM_CASE="$COMROOT/wofs.${PDY}/${cyc}/${domain}"

    mkdir -p "$BACKUP/$domain"

    for name in \
        "radars_${PDY}_${domain}.sh" \
        "WOFS_domain_${PDY}_${domain}.png" \
        "realtime.cfg.${PDY}.${domain}" \
        "config.radar.yaml" \
        "config.satellite.yaml"
    do

        if [[ -f "$COM_CASE/$name" ]]; then

            cp -p "$COM_CASE/$name" "$BACKUP/$domain/"

        fi

    done

done

echo "[PASS] Existing domain configurations preserved"
echo "Backup: $BACKUP"

#-----------------------------------------------------------------------
# 3. Print submission settings.
#-----------------------------------------------------------------------

echo "=================================================="
echo "WOFS DOMAIN_SETUP FOR DA"
echo "=================================================="
echo "HOMEwofs:       $HOMEwofs"
echo "CDATE:          $CDATE"
echo "Domains:        ${DOMAINS[*]}"
echo "DATAROOT:       $DATAROOT"
echo "COMROOT:        $COMROOT"
echo "DA_OBS_COMROOT: $DA_OBS_COMROOT"
echo "Configuration:  $DOMAIN_SETUP_CONFIG"
echo "=================================================="

#-----------------------------------------------------------------------
# 4. Submit the existing DOMAIN_SETUP controller.
#-----------------------------------------------------------------------

LOG_DIR="$DATAROOT/logs/wofsv1.0/domain_setup"

mkdir -p "$LOG_DIR"

JOB_ID="$(sbatch \
    --parsable \
    --export=ALL \
    --account=wofs \
    --job-name=domain_setup_da \
    --output="$LOG_DIR/domain_setup_da.%j.out" \
    --error="$LOG_DIR/domain_setup_da.%j.err" \
    "$HOMEwofs/workflow/shell/domain_setup/jwofs_domain_setup.sh")"

JOB_ID="${JOB_ID%%;*}"

echo
echo "DOMAIN_SETUP_CONTROLLER_JOB_ID=$JOB_ID"
echo "Controller log: $LOG_DIR/domain_setup_da.${JOB_ID}.out"
echo "Controller error: $LOG_DIR/domain_setup_da.${JOB_ID}.err"

echo
echo "DOMAIN_SETUP_CONTROLLER_SUBMITTED"
