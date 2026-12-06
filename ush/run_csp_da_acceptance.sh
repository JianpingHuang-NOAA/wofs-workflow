#!/bin/bash
#=======================================================================
# Step 16.13.5 / Step 16.14
#
# Integrated three-cycle CSP DA acceptance experiment.
# Default: dry run. Set DA_DRY_RUN=NO and explicit confirmations to submit.
# Optional: DA_ACCEPTANCE_SOURCE_CONFIG, DA_ACCEPTANCE_RADAR_INPUT_DIR,
#           DA_ACCEPTANCE_SAT_INPUT_DIR, DA_ACCEPTANCE_BASE.
#
# Platform: NOAA Ursa
# Case:     2026110215
# Domain:   CSP
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

export HOMEwofs="$(
    cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P
)"

cd "$HOMEwofs"

export CDATE=2026110215
export PDY="${CDATE:0:8}"
export cyc="${CDATE:8:2}"
export region=CSP

export DATAROOT="${DATAROOT:-/scratch3/NCEPDEV/stmp/$USER}"

export COMROOT="${COMROOT:-$DATAROOT/com/wofs/v1.0}"

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

START_TIME=202611021500
END_TIME=202611021530

COM_CASE="$COMROOT/wofs.$PDY/$cyc/$region"

SOURCE_CONFIG="${DA_ACCEPTANCE_SOURCE_CONFIG:-$COM_CASE/realtime.cfg.$PDY.$region}"

export DA_DRY_RUN="${DA_DRY_RUN:-YES}"
[[ "$DA_DRY_RUN" == YES || "$DA_DRY_RUN" == NO ]] ||
    die "Invalid DA_DRY_RUN"

CONTROLLER="$HOMEwofs/scripts/exwofs_da_cycling.sh"

SUBMITTER="$HOMEwofs/workflow/shell/da/submit_da_cycling.sh"

#-----------------------------------------------------------------------
# 1. Confirm source integration.
#-----------------------------------------------------------------------

[[ -x "$WOFS_PYTHON" ]] ||
    die "Missing Python: $WOFS_PYTHON"

[[ -s "$SOURCE_CONFIG" ]] ||
    die "Missing runtime configuration: $SOURCE_CONFIG"

SOURCE_CONFIG="$(realpath -e "$SOURCE_CONFIG")"

[[ -x "$SUBMITTER" ]] ||
    die "Missing DA submitter: $SUBMITTER"

for marker in \
    DA_DEPENDENCY_PROTECTION_V1 \
    DA_RESTART_PROTECTION_V1
do

    grep -qF "$marker" "$CONTROLLER" ||
        die "Required integration missing: $marker"

    echo "[PASS] $marker"

done

#-----------------------------------------------------------------------
# 2. Create an isolated acceptance experiment.
#-----------------------------------------------------------------------

ACCEPTANCE_BASE="${DA_ACCEPTANCE_BASE:-$DATAROOT/da_acceptance/$CDATE/$region}"
[[ "$ACCEPTANCE_BASE" == /* ]] || die "Acceptance base must be absolute"

mkdir -p "$ACCEPTANCE_BASE"

ACCEPTANCE_ROOT="$(
    mktemp -d "$ACCEPTANCE_BASE/run.XXXXXXXX"
)"

export ACCEPTANCE_ROOT

export SOURCE_CONFIG

export ACCEPTANCE_CONFIG="$ACCEPTANCE_ROOT/realtime.cfg.$PDY.$region"

export ACCEPTANCE_DA_DIR="$ACCEPTANCE_ROOT/DA"

mkdir -p "$ACCEPTANCE_DA_DIR" "$ACCEPTANCE_ROOT/work"

#-----------------------------------------------------------------------
# 3. Generate experiment-specific runtime configuration.
#
# Preserve scientific parameters and read-only input paths; rebase checkout
# paths and isolate the DA work and publication directories.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - "$START_TIME" "$END_TIME" <<'PYCONFIG'
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(os.environ["HOMEwofs"]) / "ush"))
from read_da_runtime_config import read_config, get_schedule

source = Path(os.environ["SOURCE_CONFIG"])
target = Path(os.environ["ACCEPTANCE_CONFIG"])
config = read_config(source)
old_home = config["HOMEwofs"].rstrip("/")
new_home = os.environ["HOMEwofs"]
if not old_home.startswith("/"):
    raise ValueError("Invalid source HOMEwofs")

for key, expected in {"CDATE": "2026110215", "region": "CSP",
                      "ENS_SIZE": "36", "cycleinterval": "15",
                      "PRIOR_INF": "1"}.items():
    if config.get(key) != expected:
        raise ValueError(f"Unexpected {key}: {config.get(key)!r}")
cycles = get_schedule(config, sys.argv[1], sys.argv[2])
if len(cycles) != 3 or not cycles[0]["first_cycle"]:
    raise ValueError("Expected three cycles starting at the initial DA cycle")

updated = dict(config)
for key, value in config.items():
    if value == old_home or value.startswith(old_home + "/"):
        updated[key] = new_home + value[len(old_home):]

updated["DATAROOT"] = str(Path(os.environ["ACCEPTANCE_ROOT"]) / "work")
updated["DA_COM_DIR"] = os.environ["ACCEPTANCE_DA_DIR"]
for key, env in (("DA_RADAR_INPUT_DIR", "DA_ACCEPTANCE_RADAR_INPUT_DIR"),
                 ("DA_SAT_INPUT_DIR", "DA_ACCEPTANCE_SAT_INPUT_DIR")):
    if os.environ.get(env):
        updated[key] = os.environ[env]

for key in ("REAL_IC_COM_DIR", "REAL_BC_COM_DIR",
            "DA_RADAR_INPUT_DIR", "DA_SAT_INPUT_DIR"):
    path = Path(updated[key])
    if not path.is_absolute() or not path.is_dir():
        raise ValueError(f"Missing or non-absolute input directory: {key}={path}")

def require_file(path):
    if not path.is_file() or path.stat().st_size == 0:
        raise ValueError(f"Missing or empty input: {path}")

for member in range(1, int(updated["ENS_SIZE"]) + 1):
    require_file(Path(updated["REAL_IC_COM_DIR"]) / f"mem{member:02d}/wrfinput_d01_ic")
for member in range(1, int(updated["HRRRE_BCS"]) + 1):
    require_file(Path(updated["REAL_BC_COM_DIR"]) / f"mem{member:02d}/wrfbdy_d01")
for cycle in cycles:
    time = cycle["analysis_time"]
    hhmm = time[-4:]
    radar = Path(updated["DA_RADAR_INPUT_DIR"]) / time
    sat = Path(updated["DA_SAT_INPUT_DIR"])
    for product in ("dbzobs", "vrobs"):
        require_file(radar / f"{hhmm}-{product}.nc")
    for product in ("cwpobs", "goes"):
        require_file(sat / f"{hhmm}-{product}.nc")

# Retain comments, order and unchanged assignments from the source file.
lines = []
for line in source.read_text().splitlines(keepends=True):
    match = re.fullmatch(r"export\s+([A-Za-z_][A-Za-z0-9_]*)='([^']*)'", line.strip())
    if match and updated[match[1]] != config[match[1]]:
        key = match[1]
        value = updated[key]
        if any(c in value for c in ("'", "\n", "\r")):
            raise ValueError(f"Unsupported characters in {key}")
        line = f"export {key}='{value}'\n"
        print(f"[CONFIG] {key}={value}")
    lines.append(line)
with target.open("x") as out:
    out.writelines(lines)
if read_config(target) != updated:
    raise ValueError("Generated configuration does not match expected values")
print("[PASS] Acceptance configuration:", target)
print("[PASS] Input files present and nonempty")
print("[PASS] Original configuration preserved")
PYCONFIG

# Keep the launch environment consistent with the generated configuration.
RUNTIME_EXPORTS="$(
    "$WOFS_PYTHON" "$HOMEwofs/ush/read_da_runtime_config.py" \
        "$ACCEPTANCE_CONFIG" --format shell --keys DATAROOT COMROOT
)"
eval "$RUNTIME_EXPORTS"

#-----------------------------------------------------------------------
# 4. Runtime settings.
#-----------------------------------------------------------------------

# The submitter checks explicit authorization for real submissions.
# Do not set scientific confirmation flags or analysis-candidate authorization.
export WRF_CYCLING_TIME_STEP=15
export WRF_ADAPTIVE_TIME_STEP_MODE=legacy

export DA_CONTROLLER_ACCOUNT="${DA_CONTROLLER_ACCOUNT:-wofs}"
export DA_CONTROLLER_PARTITION="${DA_CONTROLLER_PARTITION:-u1-compute}"

export DA_CHILD_WAIT_SECONDS=5400
export DA_CHILD_POLL_SECONDS=10

#-----------------------------------------------------------------------
# 5. Experiment summary.
#-----------------------------------------------------------------------

echo
echo "=================================================="
echo "CSP DA ACCEPTANCE EXPERIMENT"
echo "=================================================="
echo "HOMEwofs:       $HOMEwofs"
echo "CDATE:          $CDATE"
echo "Domain:         $region"
echo "Start:          $START_TIME"
echo "End:            $END_TIME"
echo "Source config:  $SOURCE_CONFIG"
echo "Runtime config: $ACCEPTANCE_CONFIG"
echo "DA output:      $ACCEPTANCE_DA_DIR"
echo "Work directory: $DATAROOT"
echo "Dry run:        $DA_DRY_RUN"
echo "=================================================="

#-----------------------------------------------------------------------
# 6. Submit the existing operational DA workflow.
#-----------------------------------------------------------------------

bash "$SUBMITTER" \
    "$ACCEPTANCE_CONFIG" \
    "$START_TIME" \
    "$END_TIME" \
    2>&1 | tee "$ACCEPTANCE_ROOT/submission.log"

echo
echo "ACCEPTANCE_ROOT=$ACCEPTANCE_ROOT"
echo "ACCEPTANCE_CONFIG=$ACCEPTANCE_CONFIG"
echo "ACCEPTANCE_DA_DIR=$ACCEPTANCE_DA_DIR"

if [[ "$DA_DRY_RUN" == YES ]]; then
    echo "CSP_DA_ACCEPTANCE_DRY_RUN_SUCCESS"
else
    echo "CSP_DA_ACCEPTANCE_SUBMISSION_SUCCESS"
fi
