# WoFS v1.0 GSI/EnKF Data Assimilation and WRF Cycling

## 1. Overview

The GSI/EnKF data assimilation workflow follows the NCO-style
WoFS v1.0 workflow architecture on NOAA Ursa.

The implementation integrates:

- Centralized DOMAIN_SETUP runtime configuration.
- Ensemble background preparation.
- Ensemble mean calculation.
- Adaptive inflation.
- GSI observation processing.
- EnKF ensemble analysis.
- Radar reflectivity gridding.
- WRF boundary condition updates.
- Additive noise.
- Short WRF cycling integrations.
- Multi-cycle dependency and restart protection.

The reference development case is:

| Parameter | Value |
|---|---|
| Platform | NOAA Ursa |
| CDATE | 2026110215 |
| Domain | CSP |
| Ensemble size | 36 |
| DA interval | 15 minutes |
| First analysis | 202611021500 |
| Second analysis | 202611021515 |
| Third analysis | 202611021530 |

## 2. Repository organization

| Component | Repository location |
|---|---|
| Centralized configuration | parm/domain_setup/config.yaml |
| GSI/EnKF namelist scripts | ush/ |
| Tracked GSI/EnKF FIX inputs | fix/gsi_enkf/ |
| Installed GSI/EnKF FIX | fix/GSI/ |
| WRF namelists | parm/wrf/namelists/ |
| WRF boundary configuration | parm/wrf_bc/ |
| Four DA launchers | workflow/shell/gsi-enkf/ |
| Optional multi-cycle submitter | ush/run_da_cycling.sh |
| NCO-style J-jobs | jobs/ |
| NCO-style execution scripts | scripts/ |
| Supporting utilities | ush/ |
| GSI external source | sorc/GSI/ |
| WRF boundary source | sorc/wrf_bc/ |
| DART utility source | sorc/dart_utils/ |
| Installed executables | exec/ |
| Installed FIX datasets | fix/ |

## 3. Reviewer checkout and installation

Select a working directory with sufficient storage on Ursa.

    git clone --branch feature/gsi-enkf \
        https://github.com/JianpingHuang-NOAA/wofs-workflow.git \
        wofs-workflow-gsi-enkf

    cd wofs-workflow-gsi-enkf

    export HOMEwofs="$(pwd -P)"

    git branch --show-current
    git rev-parse HEAD

The reviewer must have access to the workflow repository,
external repositories, Ursa modules, and the required
Slurm account.

### 3.1 External source checkout

    bash sorc/build.sh --checkout

    bash sorc/build.sh --status

External source revisions are managed through Externals.cfg.

### 3.2 Centralized executable build

    BUILD_ACCOUNT=wofs bash sorc/build.sh --all

The build controller submits independent compilation jobs
and manages their dependencies.

GSI/EnKF compilation depends on successful WRF compilation.

The final installation job depends on successful completion
of the required component builds.

Build submission does not indicate successful compilation.

Monitor the submitted jobs using:

    squeue -u "$USER"

    sacct -X -j JOBID \
        --format=JobID,JobName%30,State,ExitCode,Elapsed

After all build and installation jobs complete:

    bash sorc/build.sh --status

### 3.3 Executables

The centralized build includes the following executables:

| Executable | Purpose |
|---|---|
| wrf.exe | WRF model integration |
| real.exe | WRF initialization |
| ndown.exe | WRF downscaling utility |
| tc.exe | WRF tropical cyclone utility |
| geogrid.exe | WPS geographical processing |
| ungrib.exe | WPS GRIB processing |
| metgrid.exe | WPS meteorological interpolation |
| upp.x | Unified Post Processor |
| average_netcdf_files_parallel.x | Ensemble mean calculation |
| wofs_gsi | GSI observation processing |
| wofs_enkf | EnKF analysis |
| init_inf | Initial adaptive inflation |
| prior_inf | Prior adaptive inflation |
| innov_mean_conv.exe | Conventional innovation processing |
| innov_mean_radiance.exe | Radiance innovation processing |
| update_wrf_bc.exe | WRF boundary condition update |
| grid_refl_obs_gsi.exe | Radar reflectivity gridding |
| add_pert_where_high_refl.exe | Additive noise |

## 4. Python runtime and FIX installation

### 4.1 Shared Python environment

Install the repository-local Python environment:

    bash sorc/install_wofs_python.sh

    export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"

    test -x "$WOFS_PYTHON"

See docs/wofs_python_runtime.md for runtime installation
and validation requirements.

### 4.2 FIX datasets

The centralized FIX installer provisions or verifies:

- WRF FIX.
- WPS geographical FIX.
- UPP FIX.
- Cartopy geographical datasets.
- GSI/EnKF FIX.
- GSI auxiliary FIX.
- CRTM 2.2.3 baseline coefficients.
- GOES-16/17/18/19 ABI supplemental coefficients.

For a new installation, configure the following variables
with approved, accessible source directories:

    export WPS_STATIC_SOURCE=/path/to/wps/static
    export CRTM_BASELINE_SOURCE=/path/to/crtm/baseline
    export CRTM_ABI_SOURCE=/path/to/abi/coefficients

These are placeholders and must be replaced with actual
Ursa source directories.

Existing valid installations are verified rather than
overwritten.

Run:

    bash sorc/install_fix.sh

Expected successful completion marker:

    WOFS_FIX_INSTALL_SUCCESS

### 4.3 GSI auxiliary FIX

The auxiliary ozone and precipitation information files
are extracted from the pinned GSI external source revision:

    b019aa4a3f32bef447a3826c08245103f44f8745

The installed files are:

    fix/GSI/wofs_global_ozinfo.txt
    fix/GSI/wofs_global_pcpinfo.txt

Their source metadata and checksums are recorded during
installation.

These auxiliary files remain provisional pending
scientific confirmation.

### 4.4 Scientific resource integrity

Verify the imported scientific resources:

    for dir in \
        fix/gsi_enkf \
        parm/wrf/namelists \
        sorc/dart_utils \
        sorc/wrf_bc
    do
        (
            cd "$HOMEwofs/$dir" &&
            sha256sum -c SHA256SUMS
        ) || break
    done

Do not regenerate checksum manifests merely to suppress
a verification failure.

## 5. DOMAIN_SETUP and retrospective inputs

### 5.1 Centralized configuration

The primary configuration file is:

    parm/domain_setup/config.yaml

It defines domain geometry, ensemble size, cycling schedule,
scientific configuration, observation paths, FIX paths,
and computational resource requirements.

The runtime configuration generator is:

    ush/generate_domain_runtime_config.py

The generated runtime configuration is consumed by the
four DA stages and downstream processing components.

### 5.2 Reference case

    export CDATE=2026110215
    export PDY="${CDATE:0:8}"
    export cyc="${CDATE:8:2}"
    export region=CSP

    export DATAROOT="/scratch3/NCEPDEV/stmp/$USER"
    export COMROOT="$DATAROOT/com/wofs/v1.0"

    export DA_OBS_COMROOT="$COMROOT"

    export DOMAIN_SETUP_CONFIG=\
"$HOMEwofs/parm/domain_setup/config.yaml"

The reviewer must configure DATAROOT, COMROOT, observation
input paths, and other retrospective input paths according
to the available data.

DA_OBS_COMROOT may point to an approved shared observation
COM directory.

### 5.3 Required retrospective inputs

| Input | Purpose |
|---|---|
| WPS geographical domain | Domain geometry |
| WRF initial conditions | Initial ensemble background |
| WRF boundary conditions | Cycling lateral boundaries |
| Radar observations | Radar data assimilation |
| Satellite observations | ABI and cloud observations |
| GSI FIX | Observation and background-error configuration |
| CRTM coefficients | Satellite radiance calculations |
| WRF FIX | WRF model integration |

Historical inputs must be staged from available archives
or existing validated products.

Do not assume that historical inputs remain available
through current real-time data feeds.

### 5.4 Generate domain runtime configurations

Review the YAML configuration before submission.

    bash ush/run_da_domain_setup.sh

The helper preserves existing domain configuration
products before submitting DOMAIN_SETUP.

Monitor both the controller and enabled domain workers.

The controller submission marker is not evidence that
the domain workers have completed successfully.

### 5.5 Generated runtime configuration

For CSP:

    export COM_CASE="$COMROOT/wofs.$PDY/$cyc/$region"

    export RUNTIME_CONFIG=\
"$COM_CASE/realtime.cfg.$PDY.$region"

    test -s "$RUNTIME_CONFIG"

    ls -lh "$RUNTIME_CONFIG"

The generated runtime configuration must belong to the
reviewer's current checkout.

Do not directly reuse a runtime configuration generated
for another user's HOMEwofs without regenerating it.

Important runtime paths include:

| Variable | Purpose |
|---|---|
| REAL_IC_COM_DIR | WRF initial conditions |
| REAL_BC_COM_DIR | WRF boundary conditions |
| DA_RADAR_INPUT_DIR | Radar observation inputs |
| DA_SAT_INPUT_DIR | Satellite observation inputs |
| DA_COM_DIR | DA working products published to COM |
| FCST_COM_DIR | Future forecast workflow products |

## 6. Centralized computational resources

Computational resources are configured in the da_resources
section of parm/domain_setup/config.yaml.

The runtime configuration generator resolves these settings
into the domain-specific runtime configuration.

The following utilities validate and load the resources:

    ush/da_resource_config.py
    ush/load_da_resources.sh

For the reference 36-member ensemble:

| Stage | Nodes | MPI tasks | CPUs/task | Memory | Walltime |
|---|---:|---:|---:|---|---|
| Background mean | 1 | 37 | 1 | 64G | 00:10:00 |
| Initial inflation | 1 | 36 | 1 | 64G | 00:05:00 |
| Prior inflation | 1 | 36 | 1 | 300G | 00:10:00 |
| Inflated mean | 1 | 37 | 1 | 64G | 00:10:00 |
| GSI observer/member | 1 | 2 | 2 | 16G | 00:15:00 |
| EnKF | 1 | 36 | 1 | 300G | 00:30:00 |
| GRID_REFL | 1 | 1 | 1 | 4G | 00:05:00 |
| WRF cycling/member | 1 | 128 | 1 | 2G/CPU | 00:10:00 |

BACKGROUND_PREP uses the maximum nodes, tasks and memory of its
component operations and the sum of their configured walltimes. For CSP:
first cycle 1 node / 37 ranks / 64G / 15 min; subsequent cycles 1 node /
37 ranks / 300G / 35 min. Individual srun steps use 37, 36 or 1 rank.
The controller resource entry remains in the config for compatibility but
is not submitted. DA_BACKGROUND_PREP_WALLTIME can override the combined
walltime, subject to site limits and actual runtime.

Background mean resources depend on ensemble size plus one.
Inflation resources depend on ensemble size.

The inflated mean stage uses the background mean
resource configuration.

GSI observer and WRF cycling resource values are per
ensemble-member job.

EnKF uses 36 MPI tasks on one compute node, not 36 nodes.

The WRF forecast resource configuration is provisional
until forecast integration is completed.

## 7. Four-step DA workflow

Each launcher invokes its matching J-job and ex-script. The optional
`ush/run_da_cycling.sh` submits the four jobs with Slurm `afterok`
dependencies (including all array elements). It does not occupy a compute
node or poll child jobs. The last requested cycle is analysis-only.

| Step | Launcher | Main inputs | COM outputs |
|---|---|---|---|
| 1 BACKGROUND_PREP | jwofs_background_prep.sh | REAL_IC or previous WRF background, previous STATE, OBS_RADAR, OBS_SATELLITE | BACKGROUND, BACKGROUND_INFLATED (later cycles), STATE_INPUT, OBS_INPUT, GRID_REFL (when needed), background_prep.complete |
| 2 GSI_OBSERVER | jwofs_gsi_observer.sh | Prepared ensemble and OBS_INPUT | GSI_OBSERVER member diagnostics and logs |
| 3 ENKF | jwofs_enkf.sh | Prepared ensemble, GSI diagnostics, STATE_INPUT | ENKF analyses, allobs_enkf, STATE |
| 4 WRF_CYCLING | jwofs_wrf_cycling.sh | ENKF, STATE, REAL_BC, GRID_REFL | Next-cycle BACKGROUND, current-cycle WRF_CYCLING member logs |

All launchers are in `workflow/shell/gsi-enkf/`. The first cycle initializes
inflation; later cycles process prior inflation and calculate the inflated
ensemble mean. GRID_REFL depends on the inflated prior mean, so Step 1
prepares it once for Step 4, rather than submitting a fifth job or repeating
it for each member. WRF-specific preparation and perturbations remain in Step 4.

### DATA and COM

Each J-job creates a unique job directory below DATAROOT and explicitly
sets and logs `KEEPDATA`. Set `KEEPDATA=YES` to retain it or `KEEPDATA=NO`
(default) to remove it after successful COM publication. The legacy
`data_keep=yes/no` alias is accepted when KEEPDATA is unset or empty;
a nonempty KEEPDATA takes precedence.
Failed jobs retain DATA; a failed publication may also leave a COM staging
area for recovery. Large products may be moved into COM staging when DATA
is not retained. Initial backgrounds link to persistent REAL_IC products,
not to temporary DATA. Do not remove REAL_IC during the event.

Step 1 publishes the four common observation files in `DA/<analysis>/OBS_INPUT`.
GSI members link to these read-only snapshots; WRF backgrounds and other
potentially writable inputs remain private. `GSI_OBS_PRIVATE_COPY=YES` is a
compatibility fallback if the external GSI reader requires writable files.
The GSI/EnKF science settings, including passive ABI handling and the
existing external source pins, are unchanged.

## 8. Reviewer execution

Use the existing DOMAIN_SETUP runtime config. A dry run is the default:

    export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"
    bash ush/run_da_cycling.sh "$RUNTIME_CONFIG" 202611021500 202611021530

Or discover the config from COMROOT, CDATE and domain:

    bash ush/run_da_cycling.sh --domain CSP 202611021500 202611021530

The three-cycle schedule contains 11 workflow-level submissions (4+4+3).
No Slurm jobs are submitted in dry-run mode. To execute an isolated acceptance,
use the existing acceptance launcher, with explicit science confirmations:

    export DA_DRY_RUN=NO
    export GSI_SCIENCE_CONFIG_CONFIRMED=YES
    export GSI_ABI_INPUT_CONFIRMED=YES
    export ENKF_SCIENCE_CONFIG_CONFIRMED=YES
    export WRF_ALLOW_ANALYSIS_CANDIDATE=YES
    export KEEPDATA=NO
    export DA_ACCOUNT=wofs DA_PARTITION=u1-compute DA_QOS=debug
    export DA_BACKGROUND_PREP_WALLTIME=00:15:00
    bash ush/run_csp_da_acceptance.sh

The 15-minute override is a proposed CSP starting point, not a measured
requirement. Confirm site QOS limits. The science flags authorize development
execution, not scientific or operational approval. Use the acceptance
launcher with explicit DA_ACCEPTANCE_SOURCE_CONFIG and observation overrides
if the original COM inputs are unavailable. It creates a new DATA/DA root.
For general execution use `DA_DRY_RUN=NO bash ush/run_da_cycling.sh ...`.
Do not submit both interfaces for the same case.

## 9. Monitoring and acceptance criteria

The submitter writes `DA/.submissions/jobs.*.tsv` with stage IDs and
submission intents. Monitor with `squeue` and `sacct`. A submission marker
is not evidence of successful computation. Per-cycle submission markers
prevent accidental duplicate scheduling. If a job fails, inspect the
manifest, active jobs and published outputs before manual recovery; no
automatic deletion or resubmission is performed. The four launchers can be
submitted individually with the documented runtime arguments and resources.
For long events, site limits on pending array tasks may require scheduling
in windows; the current submitter does not automatically throttle windows.
For a nonfinal window, set `DA_ADVANCE_LAST=YES` so its last cycle also
runs WRF and publishes the next background. Submit the next window only
after that WRF array completes successfully.

One integrated acceptance should verify the 36-member three-cycle run,
required COM products, DATA cleanup, equivalent-input legacy comparisons,
and wall-clock performance (separate queue wait from execution time).
Use equivalent observations, IC/BC, science settings and resources for
legacy comparisons. No new scientific equivalence or speed claim is made
until the refactored workflow is run on Ursa.

## 10. Development validation and limitations

The three-cycle CSP development acceptance was completed
on NOAA Ursa for the reference case 2026110215.

The subsequent centralized resource integration was
reviewed using source-level and static validation.

A new complete computational regression of the four-step refactoring has not been performed.

For EnKF job 28152073 at 202611021515:

| Metric | Value |
|---|---:|
| Compute nodes | 1 |
| MPI tasks | 36 |
| CPUs per task | 1 |
| Requested memory | 300G |
| Total elapsed time | 205 seconds |
| EnKF executable time | 66.91 seconds |
| Analysis update time | 42.33 seconds |
| Time outside executable | 138.09 seconds |

The 36-task configuration is retained.

Increasing the MPI task count has not been benchmarked.
No measured performance improvement is claimed.

Remaining limitations include:

- Scientific confirmation of provisional settings.
- Reviewer access to retrospective inputs and FIX datasets.
- Confirmation of redistribution permissions for imported
  scientific resources.
- Clean-checkout build and execution validation.
- Computational validation of other domains.
- Full ensemble forecast integration.
- Forecast postprocessing and plotting.
- Final end-to-end workflow acceptance.

This implementation is under development and is not
operationally validated.

## 11. Related documentation

- [DOMAIN_SETUP](domain_setup.md)
- [Shared Python runtime](wofs_python_runtime.md)
- [CRTM FIX provisioning](crtm_fix_provisioning.md)
- [WRF FIX provisioning](wrf_fix_provisioning.md)
- [WPS FIX provisioning](wps_fix_provisioning.md)
- [UPP FIX provisioning](upp_fix_provisioning.md)
- [BC_PREP configuration](bc_prep_configuration.md)
- [BC_PREP perturbation](bc_prep_perturb_execution.md)
