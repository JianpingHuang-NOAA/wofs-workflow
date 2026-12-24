# WoFS v1.0 WRF Forecast — Reviewer Guide

## 1. Overview

This guide supports review of [PR #10](https://github.com/JianpingHuang-NOAA/wofs-workflow/pull/10), which integrates the legacy NSSL forecast component into the NCO-style WoFS v1.0 workflow on NOAA Ursa. It builds on the DA workflow merged through PR #6. See the [GSI/EnKF guide](gsi_enkf_da_cycling.md) for the upstream workflow and installation requirements.

The forecast component reads completed EnKF analyses and REAL lateral boundary conditions, prepares a private runtime for each ensemble member, updates the boundaries, integrates WRF, validates forecast timestamps and publishes products to COM. Forecast jobs do not apply DA cycling additive noise.

### Reference case

| Parameter | Value |
|---|---|
| Platform | NOAA Ursa |
| CDATE / region | 2026110215 / CSP |
| Domain | 300 × 300 horizontal grid cells; 50 vertical levels |
| DA ensemble / forecast ensemble | 36 / 18 |
| HRRRE boundary ensemble | 18 |
| DA interval | 15 minutes |
| DA period | 202611021500–202611030300 |
| First forecast initialization | 202611021700 |
| Last forecast initialization | 202611030300 |
| Forecast output cadence | 5 minutes for wrfwof; history at start and end |

All times are UTC. An hourly initialization runs for six hours, and a half-hour initialization runs for three hours. The two-hour spin-up precedes the first scheduled forecast. The final forecast ends at 0900 UTC on November 3.

## 2. Repository organization

| Component | Repository location |
|---|---|
| Centralized configuration | `parm/domain_setup/config.yaml` |
| Forecast controller | `ush/run_wofs_forecast.sh` |
| Forecast schedule and resources | `ush/forecast_config.py` |
| Slurm member launcher | `workflow/shell/forecast/jwofs_wrf_forecast.sh` |
| NCO-style J-job | `jobs/JWOFS_WRF_FORECAST` |
| Execution script | `scripts/exwofs_wrf_forecast.sh` |
| Runtime preparation | `ush/prepare_wrf_runtime.sh` |
| Namelist generator | `ush/prepare_wrf_namelist.py` |
| WRF and boundary update | `ush/run_wrf.sh` |
| Input validation | `ush/check_wrf_state.py` |
| COM publication | `ush/publish_wrf_forecast.py` |
| Forecast templates | `parm/wrf/namelists.WOFS.fcst/` |
| Forecast variable selection | `parm/wrf/forecast_vars_d01.txt` |
| Verified forecast boundary namelist for this case | `parm/wrf_bc/input.nml.conv1` |
| Configuration tests | `tests/check_forecast_config.py` |
| Boundary coverage tests | `tests/check_wrf_state.py` |
| Publication tests | `tests/check_publish_wrf_forecast.py` |

The 36 member-specific forecast templates and variable-selection file are retained. The cycling and forecast templates incorporate the reviewed radiation and aerosol settings (`ra_lw_physics=4`, `ra_sw_physics=4`, and `aer_opt=3`). Runtime-specific settings are applied by the namelist generator. See [forecast scientific validation](wofs_forecast_scientific_validation.md) for detailed results.

## 3. Reviewer checkout and installation

Choose a working directory with adequate storage and access to the GitHub repository, external sources, Ursa modules and Slurm account.

```bash
git clone --branch feature/forecast \
    https://github.com/JianpingHuang-NOAA/wofs-workflow.git \
    wofs-workflow-forecast

cd wofs-workflow-forecast
export HOMEwofs="$(pwd -P)"

git branch --show-current
git rev-parse HEAD
```

The initially submitted PR #10 implementation is commit
`15dbc69ce15a1178a9db03ba9c3d142de4514bd2`.
Record the actual reviewed revision, since documentation or subsequent fixes may advance the branch.

### 3.1 External source checkout and build

For a fresh installation:

```bash
bash sorc/build.sh --checkout
bash sorc/build.sh --status

BUILD_ACCOUNT=wofs bash sorc/build.sh --all
```

The build controller uses pinned external revisions in Externals.cfg. Monitor its Slurm jobs with `squeue -u "$USER"` and `sacct -X -j JOBID`. Wait until the build and final installation have completed; submission alone is not success.

For forecast execution the required executables are `exec/wrf.exe` and `exec/update_wrf_bc.exe`. An approved, compatible prebuilt installation can be reused rather than rebuilt; record its provenance and checksums. Upstream DA reproduction also requires the GSI/EnKF executables.

### 3.2 Python environment and FIX

```bash
bash sorc/install_wofs_python.sh
export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"
test -x "$WOFS_PYTHON" && echo "PASS" || echo "FAIL"

# Configure approved FIX source paths as explained in the DA guide.
bash sorc/install_fix.sh

test -x exec/wrf.exe && echo "PASS" || echo "FAIL"
test -x exec/update_wrf_bc.exe && echo "PASS" || echo "FAIL"
test -s fix/WRF/run/LANDUSE.TBL && echo "PASS" || echo "FAIL"

"$WOFS_PYTHON" -c 'import numpy, netCDF4; print(numpy.__version__, netCDF4.__version__)'
"$WOFS_PYTHON" tests/check_forecast_config.py
"$WOFS_PYTHON" tests/check_wrf_state.py
"$WOFS_PYTHON" tests/check_publish_wrf_forecast.py
```

Expected: 35 regression tests pass (9 configuration, 12 boundary coverage, and 14 publication tests). The FIX installer may require site-specific WPS/CRTM source paths; follow [GSI/EnKF installation](gsi_enkf_da_cycling.md) and [Python runtime](wofs_python_runtime.md). The runtime loader uses the pinned Ursa module stack. Do not commit installed binaries, FIX datasets or the Python environment.

## 4. DOMAIN_SETUP and retrospective inputs

### 4.1 Centralized configuration

For the reference case, review the following YAML values before generating a runtime configuration:

| Setting | Value |
|---|---:|
| ENS_SIZE | 36 |
| FCST_SIZE | 18 |
| HRRRE_BCS | 18 |
| FCST_SPINUP_MINUTES | 120 |
| FCST_MINUTES_00 | 360 |
| FCST_MINUTES_30 | 180 |
| WRF_FCORES | 128 |
| FCST_NTASKS_30 | 72 |

The forecast configuration is resolved from the generated domain runtime file. The standard forecast path is `FCST_COM_DIR=${COMOUT_DOMAIN}/FCST`. Review the configured DA end time, domain, and Slurm resources.

### 4.2 Generate the reviewer's runtime configuration

```bash
export CDATE=2026110215
export PDY="${CDATE:0:8}"
export cyc="${CDATE:8:2}"
export region=CSP
export DATAROOT="/scratch3/NCEPDEV/stmp/$USER/wofs_forecast_review"
export COMROOT="$DATAROOT/com/wofs/v1.0"
export DA_OBS_COMROOT="$COMROOT"
export DOMAIN_SETUP_CONFIG="$HOMEwofs/parm/domain_setup/config.yaml"

# Review YAML and enable the intended domain before submission.
bash ush/run_da_domain_setup.sh
```

Wait for the domain worker to complete successfully. Inspect the generated configuration; do not reuse another user's configuration that points to their executable or checkout paths.

```bash
export COM_CASE="$COMROOT/wofs.$PDY/$cyc/$region"
export SOURCE_CFG="$COM_CASE/realtime.cfg.$PDY.$region"
test -s "$SOURCE_CFG" && echo "PASS" || echo "FAIL"
```

### 4.3 Required inputs

For each forecast initialization, the following products must be available before submission:

| Input | Required location |
|---|---|
| 36 analysis members | `DA_COM_DIR/<cycle>/ENKF/wrfinput_d01.1` through `.36` |
| Analysis receipt | `DA_COM_DIR/<cycle>/ENKF/analysis_candidate.json` |
| State receipt | `DA_COM_DIR/<cycle>/STATE/state_complete.json` |
| 18 REAL BC files | `REAL_BC_COM_DIR/mem01/wrfbdy_d01` through `mem18/wrfbdy_d01` |
| Forecast namelist | `parm/wrf/namelists.WOFS.fcst/namelist.input.memberN` |
| Output selection | `parm/wrf/forecast_vars_d01.txt` |
| Boundary-update namelist | Verified forecast `input.nml` equivalent |
| WRF static files | `fix/WRF/run/` |

The J-job requires an ANALYSIS_CANDIDATE receipt matching the cycle, region and ensemble size, plus a STATE_COMPLETE receipt with validated inflation. Initial states must have the correct valid time and grid. Boundary files must cover the complete forecast interval. For optional 36-member forecasts, members 19–36 reuse boundary members 1–18 via `1 + (member - 1) % HRRRE_BCS`.

For forecast-only review, the developer can provide approved read-only access to the **matching** validated E3 REAL BC and E4 DA analyses from the 1700 and 1730 UTC experiments, together with dataset provenance. Archive availability and permissions must be confirmed. Do not use the older standard COM boundary dataset for exact reproduction: it differs numerically from the E3 validation boundaries.

To generate independent DA inputs instead, follow the [DA workflow guide](gsi_enkf_da_cycling.md) and advance through at least 1730 UTC with a consistent WPS/REAL and observation dataset. The full-ensemble forecast tests do not require a new overnight DA run if the approved validated inputs are supplied.

### 4.4 Create an isolated forecast-review configuration

Set the following two paths to the accessible, matching input directories agreed with the developer (or to the reviewer's own consistent upstream products). The DA directory must contain cycle directories; the BC directory must contain member directories. Never point forecast output at the archived reference products.

```bash
export DA_INPUT="/path/to/validated/DA"
export BC_INPUT="/path/to/validated/REAL/BC"

test -d "$DA_INPUT" && echo "PASS" || echo "FAIL"
test -d "$BC_INPUT" && echo "PASS" || echo "FAIL"

export REVIEW=$(mktemp -d "$DATAROOT/forecast_review.XXXXXXXX")
export CFG="$REVIEW/realtime.cfg.20261102.CSP.review"

# Use the default 30-minute forecast walltime.
# This edits a new review copy, not the generated source configuration.
"$WOFS_PYTHON" - <<'PY'
import os
import re
from pathlib import Path

src = Path(os.environ["SOURCE_CFG"])
dst = Path(os.environ["CFG"])
root = Path(os.environ["REVIEW"])
updates = {
    "DATAROOT": str(root / "DATA"),
    "DA_COM_DIR": str(Path(os.environ["DA_INPUT"]).resolve(strict=True)),
    "REAL_BC_COM_DIR": str(Path(os.environ["BC_INPUT"]).resolve(strict=True)),
    "FCST_COM_DIR": str(root / "COM/FCST"),
    "DA_WRF_FORECAST_WALLTIME": "00:30:00",
}
lines = src.read_text()
for key, value in updates.items():
    if "'" in value or "\n" in value:
        raise ValueError(f"Unsupported path for {key}")
    lines, count = re.subn(
        rf"(?m)^export {key}='[^']*'$",
        lambda _: f"export {key}='{value}'", lines)
    if count != 1:
        raise ValueError(f"Expected one assignment for {key}, found {count}")
with dst.open("x") as f:
    f.write(lines.rstrip() + "\n")
print("REVIEW_CONFIG =", dst)
PY

"$WOFS_PYTHON" ush/read_da_runtime_config.py "$CFG" --format shell \
    --keys HOMEwofs CDATE region DA_COM_DIR REAL_BC_COM_DIR FCST_COM_DIR DATAROOT
```

The controller checks that HOMEwofs belongs to the current checkout. The override changes only review DATA, forecast publication and explicit input paths. Keep the source configuration and record the input origins for comparisons.

## 5. Forecast schedule and computational resources

The following commands are read-only; they do not submit jobs.

```bash
export WRF_FORECAST_DEVELOPMENT=NO

"$WOFS_PYTHON" ush/forecast_config.py "$CFG" --schedule

for CYCLE in 202611021700 202611021730 202611022330 202611030300; do
    "$WOFS_PYTHON" ush/forecast_config.py "$CFG" "$CYCLE"
    "$WOFS_PYTHON" ush/forecast_config.py "$CFG" "$CYCLE" --resources
done
```

Expected schedule for the 15 UTC CSP case: 49 DA cycles, 21 forecast initializations (11 hourly and 10 half-hourly). The resource settings below are per member, not per array.

| Forecast | Initialization | End | MPI ranks | Nodes |
|---|---|---|---:|---:|
| 6 hours | Nov 2 1700 | Nov 2 2300 | 128 | 1 |
| 3 hours | Nov 2 1730 | Nov 2 2030 | 72 | 1 |
| Overnight 3 hours | Nov 2 2330 | Nov 3 0230 | 72 | 1 |
| Final 6 hours | Nov 3 0300 | Nov 3 0900 | 128 | 1 |

Reference allocation: one CPU per rank and 2 GB per CPU. The default forecast walltime is 30 minutes and the default forecast QOS is batch. The QOS can be overridden through DA_QOS. Recent completed CSP forecast jobs used batch QOS with a 30-minute walltime. Verify the site/account QOS limit and available quota before running:

```bash
sacctmgr show qos format=Name,MaxWall
df -h "$REVIEW"
```

The full 1700 and 1730 ensembles produced roughly 3.7 TB of COM data in the reported development experiments. Additional DATA, logs and temporary publication copies require extra storage. Start with a single member when testing access and resources.

## 6. NCO-style execution workflow

```text
run_wofs_forecast.sh
  -> Slurm member array
    -> jwofs_wrf_forecast.sh
      -> JWOFS_WRF_FORECAST
        -> exwofs_wrf_forecast.sh
          -> prepare_wrf_runtime.sh
          -> check_wrf_state.py
          -> run_wrf.sh (boundary update, WRF integration)
          -> publish_wrf_forecast.py
```

The launcher submits one initialization at a time, after its analysis/state receipts exist. It does not automatically wait for later DA cycles. Each member uses a unique DATA directory with private IC and BC copies. The boundary update modifies the private boundary file, not the source. Publication uses a staged directory and a lock, and refuses to overwrite an existing completed member. The publisher requires exactly two single-record wrfout history files at the initialization and terminal times, and one wrfwof record at every five-minute output time, including both endpoints. Missing, duplicate, unexpected, or out-of-range records are rejected. The all-member receipt is published after all configured forecast members have been published.

## 7. Reviewer execution on Ursa

### 7.1 Verify inventory and configure launcher

```bash
settings=$("$WOFS_PYTHON" ush/read_da_runtime_config.py "$CFG" \
    --format shell --keys DA_COM_DIR REAL_BC_COM_DIR FCST_COM_DIR)
eval "$settings"

for CYCLE in 202611021700 202611021730; do
    test -s "$DA_COM_DIR/$CYCLE/ENKF/analysis_candidate.json" && echo "PASS" || echo "FAIL"
    test -s "$DA_COM_DIR/$CYCLE/STATE/state_complete.json" && echo "PASS" || echo "FAIL"
    for m in $(seq 1 36); do
        test -s "$DA_COM_DIR/$CYCLE/ENKF/wrfinput_d01.$m" && echo "PASS" || echo "FAIL"
        test -s "parm/wrf/namelists.WOFS.fcst/namelist.input.member$m" && echo "PASS" || echo "FAIL"
    done
    test ! -e "$FCST_COM_DIR/$CYCLE" && echo "PASS" || echo "FAIL"
done

for m in $(seq -w 1 18); do
    test -s "$REAL_BC_COM_DIR/mem$m/wrfbdy_d01" && echo "PASS" || echo "FAIL"
done

export WRF_FORECAST_TEMPLATE_DIR="$HOMEwofs/parm/wrf/namelists.WOFS.fcst"
export WRF_FORECAST_VARS="$HOMEwofs/parm/wrf/forecast_vars_d01.txt"
export WRF_FORECAST_BC_NML="$HOMEwofs/parm/wrf_bc/input.nml.conv1"
test -s "$WRF_FORECAST_BC_NML" && echo "PASS" || echo "FAIL"
sha256sum "$WRF_FORECAST_BC_NML"

export WRF_FORECAST_DEVELOPMENT=NO
export WRF_ALLOW_ANALYSIS_CANDIDATE=YES
export KEEPDATA=NO
export DA_ACCOUNT=wofs DA_PARTITION=u1-compute DA_QOS=batch
```

The original input.nml.conv1 in commit dddc851 was byte-verified against the historical forecast boundary-update namelist for this case (SHA-256: `f493c3f7af7e8b89b59ac3f071ff6afa800bc42a152c5a60ecffa827a947f3e0`). Commit 993a114 subsequently changed indentation without changing namelist parameter values. The current tracked version has SHA-256: `f66a01d809bf4fe285cacb55254b53198231ca2841e311d12ba19a96ac43305e`. The original checksum was also recovered from archived F11, F13, F21, and R10 forecast experiment files. Use the appropriate checksum when verifying historical or current repository provenance. The explicit analysis-candidate flag permits development execution; it is not scientific or operational approval. KEEPDATA=NO removes private DATA only after successful publication; use YES for a targeted debugging experiment.

### 7.2 Optional smoke test

Run a single member of the actual scheduled six-hour forecast:

```bash
JOB_ID=$(bash ush/run_wofs_forecast.sh "$CFG" 202611021700 1)
echo "$JOB_ID"
```

Wait for successful completion and verify its member receipt before submitting remaining members. To test the default 18-member ensemble after member 1 succeeds, use array 2-18. The launcher refuses an existing member output. A 1530 UTC run with WRF_FORECAST_DEVELOPMENT=YES is a controlled development test, not a scheduled historical forecast start.

### 7.3 Full-ensemble execution

For a fresh output directory (skip the first submission if you completed the smoke test; instead use 2-18 as described above):

```bash
JOB6=$(bash ush/run_wofs_forecast.sh "$CFG" 202611021700)
JOB3=$(bash ush/run_wofs_forecast.sh "$CFG" 202611021730)
echo "SIX_HOUR_JOB=$JOB6 THREE_HOUR_JOB=$JOB3"
```

Omitting the array argument submits all configured members. Explicit arrays such as 1,9,18 allow testing the default member mapping; the accepted array syntax is digits, commas and hyphens (no percent throttle in this launcher). Submit smaller disjoint member groups if scheduler or storage limits require it. Do not submit duplicate arrays for a cycle.

## 8. Monitoring and acceptance criteria

```bash
squeue -u "$USER"
sacct -X -j JOBID --format=JobID,State,ExitCode,Elapsed,AllocCPUS
```

Logs are stored under `FCST_COM_DIR/logs/<cycle>/<array-job>_<member>.out` and `.err`. The expected successful markers are:

- WRF_RUNTIME_PREPARATION_SUCCESS
- UPDATE_WRF_BC_EXECUTION_SUCCESS
- WRF_EXECUTION_SUCCESS
- EXWOFS_WRF_FORECAST_SUCCESS
- JWOFS_WRF_FORECAST_LAUNCHER_SUCCESS

A submission or an empty queue alone is not a pass; require Slurm COMPLETED/0:0 for every member and a complete output inventory.

### 8.1 COM outputs

```text
FCST_COM_DIR/
  202611021700/
    mem01/
      wrfout_d01_2026-11-02_17:00:00
      wrfout_d01_2026-11-02_23:00:00
      wrfwof_d01_2026-11-02_17:00:00 ... every 5 minutes ...
      forecast_member.json
      namelist.input
      runtime_sources.txt
    ...
    mem18/
    forecast_complete.json
  202611021730/
    mem01/ ... mem18/
    forecast_complete.json
  logs/
```

Expected inventory excludes namelists, logs and receipts:

| Forecast | wrfwof per member | wrfout per member | All forecast files (18 members) |
|---|---:|---:|---:|
| 1700–2300 | 73 | 2 | 1350 |
| 1730–2030 | 37 | 2 | 702 |

### 8.2 Review output inventory and receipts

Use this compact check after both full ensembles finish. It verifies the exact expected filenames, receipt member identity and time bounds, and nonempty products. The publisher already validates NetCDF output times on compute nodes; an independent full NetCDF or byte comparison should also run on compute nodes.

```bash
export FCST_COM_DIR
export FCST_SIZE
: "${FCST_SIZE:?Load FCST_SIZE from the generated runtime configuration}"
"$WOFS_PYTHON" - <<'PY'
import json
import os
from pathlib import Path
from datetime import datetime, timedelta

size = int(os.environ["FCST_SIZE"])
assert size > 0
root = Path(os.environ["FCST_COM_DIR"])
for cycle, minutes in (("202611021700", 360), ("202611021730", 180)):
    start = datetime.strptime(cycle, "%Y%m%d%H%M")
    end = start + timedelta(minutes=minutes)
    def suffix(t):
        return t.strftime("%Y-%m-%d_%H:%M:%S")
    aux = {"wrfwof_d01_" + suffix(start + timedelta(minutes=m))
           for m in range(0, minutes + 1, 5)}
    hist = {"wrfout_d01_" + suffix(t) for t in (start, end)}
    directory = root / cycle
    full = json.loads((directory / "forecast_complete.json").read_text())
    assert full["status"] == "FORECAST_COMPLETE"
    assert len(full["members"]) == size
    assert {r["member"] for r in full["members"]} == set(range(1, size + 1))
    total = 0
    for m in range(1, size + 1):
        member = directory / f"mem{m:02d}"
        r = json.loads((member / "forecast_member.json").read_text())
        assert r["member"] == m and r["initialization"] == cycle
        assert r["end"] == end.strftime("%Y%m%d%H%M")
        assert r["status"] == "FORECAST_MEMBER_COMPLETE"
        assert r == next(x for x in full["members"] if x["member"] == m)
        products = {p.name for p in member.iterdir()
                    if p.name.startswith(("wrfwof_d01_", "wrfout_d01_"))}
        assert products == aux | hist, (cycle, m)
        assert products <= set(r["files"]), (cycle, m)
        assert all((member / p).is_file() and
                   (member / p).stat().st_size > 0 for p in products)
        total += len(products)
    print(f"{cycle}: MEMBERS={size}/{size} FILES={total} STATUS=PASS")
PY
```

The aggregate receipt's scientific_validation_complete flag is not an assertion of scientific acceptance. Use a controlled comparison and documented provenance for scientific conclusions.

## 9. Scientific reproducibility and review scope

The operational default uses 36 cycling members and 18 free
forecast members. The initial development validation used the expanded 36-member
forecast configuration. These historical results are retained
for reproducibility. The subsequent F17 experiment validated
the default 18-member forecast configuration against the
corresponding members of the previous converted experiment.



For a controlled binary comparison, hold the analysis, boundary files, WRF/BC-update executables, FIX tables, namelist and MPI decomposition fixed. Compare corresponding wrfwof and wrfout files using cmp or SHA-256 on compute nodes. If bytes differ, examine all NetCDF variable values, dimensions and attributes, separating metadata differences from numerical fields. Do not assume that two independently generated DA/REAL datasets are interchangeable.

| Completed development validation | Result |
|---|---:|
| Scheduled 1700 six-hour ensemble | 36/36 members; 2700/2700 files |
| Scheduled 1730 three-hour ensemble | 36/36 members; 1404/1404 files |
| Controlled three-hour byte comparison (members 1, 19, 36) | 117/117 |
| Controlled six-hour byte comparison (members 1, 19, 36) | 225/225 |
| Historical controlled member-1 variable comparisons | 6584/6584 exact across 75 files |
| Historical controlled member-1 whole-file comparisons | 4/75 byte-identical; 71 with XTIME metadata differences |
| Full forecast schedule and namelist validation | 21/21; 756/756 |
| Cross-midnight namelists | 324 |
| Selected overnight integrations using archived legacy analyses | 4/4; 264 products |
| Ensemble probability independent statistical checks | 864/864 |
| Forecast configuration regression tests | 9/9 |
| Boundary temporal coverage regression tests | 12/12 |
| Forecast publication regression tests | 14/14 |
| F17 default 18-member forecast execution | 36/36 integrations; 2052/2052 files |
| F17 whole-file comparison against previous converted 36-member experiment | 1981/2052 byte-identical |
| F17 variable comparisons in 71 byte-different files | 5822/5822 identical |

The historical comparison was a controlled member-1 experiment, not an assertion of binary identity of all 36 members against the legacy 18-member archive. The overnight integration tests used archived legacy initial analyses, not newly produced overnight converted DA analyses.

## 10. Limitations and remaining system integration

- Full overnight DA-to-forecast execution with a consistent standard COM input dataset has not yet been demonstrated.
- The validated forecasts remain in their isolated validation COM. The older standard COM REAL BC dataset differs numerically in all 18 members (97 common differing variables); its upstream discrepancy is documented, not resolved. Standard COM path configuration is validated but publication of the two complete validated ensembles to that inconsistent case was deliberately not performed.
- Forecast scheduling is explicit per initialization; automatic DA/forecast orchestration, POST/PLOT, and other platform acceptance tests remain outside this PR.
- Reviewers should use a small smoke test before full-ensemble execution and record input provenance, resource settings, job IDs and receipt summaries. No need to regenerate the entire historical case solely for source review.

## 11. Related documentation

- [Forecast implementation](wofs_forecast.md)
- [Forecast scientific validation](wofs_forecast_scientific_validation.md)
- [GSI/EnKF DA and WRF cycling](gsi_enkf_da_cycling.md)
- [DOMAIN_SETUP](domain_setup.md)
- [Python environment](wofs_python_runtime.md)
- [WRF FIX provisioning](wrf_fix_provisioning.md)
