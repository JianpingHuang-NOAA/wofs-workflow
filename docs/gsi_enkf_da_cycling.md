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
| 1 BACKGROUND_PREP | jwofs_background_prep.sh | REAL_IC or previous WRF background, previous STATE, selected radar, satellite and conventional observations | BACKGROUND, BACKGROUND_INFLATED (later cycles), STATE_INPUT, OBS_INPUT, GRID_REFL (when needed), background_prep.complete |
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

Step 1 publishes selected observations in
`DA/<analysis>/OBS_INPUT`, together with `selected.txt`,
`sources.tsv`, and a cycle-specific `gsiparm.anl`.

GSI members consume the same read-only observation snapshot.
WRF backgrounds and other potentially writable inputs remain private.
`GSI_OBS_PRIVATE_COPY=YES` remains available for compatibility.

RUN240 incorporates conventional observations and passive ABI G16
configuration while preserving the settings of selected GSI observation rows.

## 8. Reviewer execution

Use the existing DOMAIN_SETUP runtime config and an explicit observation
selection file. Configure selected observation inputs as described below.
A dry run is the default:

    export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"
    export DA_OBS_SELECTION_FILE=/path/to/observation_selection.txt
    export DA_DRY_RUN=YES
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

### Required cycle-dependent observation selection

Export `DA_OBS_SELECTION_FILE` pointing to a readable, nonempty
text file outside the repository.

Each requested cycle requires exactly one row with the format:

    YYYYMMDDHHMM dbz [vr] [cwp] [abi] [okmeso] [prepbufr]

DBZ is mandatory. Other observation types are selected explicitly.
Duplicate cycles, duplicate observation types, unknown observation types,
and missing or empty selected inputs are rejected.

Example syntax, not the actual RUN240 inventory:

    202611021500 dbz cwp okmeso
    202611021515 dbz cwp abi okmeso prepbufr
    202611021530 dbz cwp okmeso

| Token | Snapshot filename |
|---|---|
| dbz | dbzobs.nc |
| vr | vrobs.nc |
| cwp | cwpobs.nc |
| abi | goes.nc |
| okmeso | okmeso.mdf |
| prepbufr | prepbufr |

Radar and satellite input roots are defined by the runtime configuration.

For conventional observations, export:

    export DA_CONVENTIONAL_INPUT_DIR=/path/to/conventional_inputs

Selected conventional files must reside under the corresponding
YYYYMMDDHHMM subdirectory.

For OKMesonet, also export:

    export DA_OKMESO_GEOINFO=/path/to/geoinfo.csv

PREPBUFR is permitted only at HH:15. RUN240 uses the corresponding
HH:00 source file staged under the HH:15 input directory.
The workflow does not automatically discover or retime PREPBUFR files.

For ABI G16, export:

    export GSI_ABI_INPUT_CONFIRMED=YES

All requested cycles are validated before job submission.
BACKGROUND_PREP publishes selected observations and metadata.
Existing snapshots are checked for inventory, byte identity,
and metadata consistency before reuse.

ENKF requires conventional diagnostics for every member and
`diag_abi_g16_ges` diagnostics when ABI is selected.

When ABI is not selected, both inflation files remain required.
Satellite bias outputs may be absent, but if present both
must be nonempty. The ABI-enabled workflow retains its
existing bias-output requirements.

Automatic real-time observation selection is outside the
current implementation scope. Observation-free cycling
is not supported.

For controlled reproducibility experiments, the runtime configuration may
specify `WRF_ADDITIVE_NOISE_SEED` as a positive integer up to 2147483647.
When unset, the existing deterministic cycle/member-specific seed is used.
The actual seed is recorded in the additive-noise receipt. A fixed seed is
an experimental override, not the standard ensemble perturbation policy.

## 12. Three-cycle scientific reproducibility validation on Ursa

### 12.1 Validation scope

The four-step NCO-style GSI/EnKF data assimilation and WRF
cycling workflow was validated on NOAA Ursa using the
following retrospective case:

- Domain: CSP.
- Case date: November 2, 2026.
- Ensemble size: 36 members.
- Analysis cycles: 1500, 1515, and 1530 UTC.
- Cycling end times: 1515, 1530, and 1545 UTC.
- Assimilated observations: radar reflectivity (DBZ)
  and cloud water path (CWP).
- GSI Observer: 24 MPI tasks and 2 OpenMP threads per task.
- EnKF: 36 MPI tasks.
- WRF cycling: 128 MPI tasks and one thread per task.

Controlled experiments used identical scientific inputs,
including member backgrounds, observation snapshots,
inflation states, member physics configurations, and
boundary conditions.

The converted and legacy GSI executables were compared
under the same scientific configuration. Both diagnostic
streams were processed independently using the converted
EnKF executable.

Separate controlled experiments compared the converted
and legacy boundary-update and WRF executables.

### 12.2 Legacy-compatible runtime settings

The controlled reproducibility experiments used:

- DA_BACKGROUND_MEAN_METHOD=LEGACY_NCO
- PRIOR_INF_DAMPING=0.9
- WRF_ADDITIVE_NOISE_SEED=1
- Legacy-compatible adaptive WRF time stepping.
- Explicit archived-case DBZ and CWP observation selection.

The LEGACY_NCO ensemble mean method reproduces the
historical 37-input averaging procedure.

The supported ensemble mean methods are:

| Method | Description |
|---|---|
| FORTRAN | Existing parallel ensemble averaging; default |
| LEGACY_NCO | Historical NCO averaging compatibility |
| NCO_EQUAL_WEIGHT | Equal-weight averaging of ENS_SIZE members |

The controlled legacy reproducibility results reported
below apply to LEGACY_NCO, not automatically to every
supported ensemble mean method.

The explicit additive-noise seed is intended for controlled
reproducibility experiments. Normal execution retains
the deterministic per-cycle and per-member seed policy
when WRF_ADDITIVE_NOISE_SEED is not specified.

### 12.3 Consolidated validation results

| Validation component | 1500 UTC | 1515 UTC | 1530 UTC |
|---|---:|---:|---:|
| Observation inputs | Exact | Exact | Exact |
| Original background members | 36/36 | 36/36 | 36/36 |
| Inflated background members | 36/36 | 36/36 | 36/36 |
| Ensemble mean numerical values | Exact | Exact | Exact |
| GSI radar diagnostic values | Exact | Exact | Exact |
| GSI CWP columns 1-23 | Exact | Exact | Exact |
| CWP column 24 differing values | 108 | 36 | 0 |
| GSI whole-file byte identity | 0/36 | 0/36 | 36/36 |
| EnKF analysis byte identity | 36/36 | 36/36 | 36/36 |
| EnKF inflation and bias state byte identity | 4/4 | 4/4 | 4/4 |
| Controlled integrated WRF background byte identity | 36/36 | 36/36 | 36/36 |

Across the three controlled DA cycles:

- 108 of 108 EnKF analysis files were byte-identical.
- 12 of 12 EnKF inflation and bias state files were
  byte-identical.
- 108 of 108 controlled WRF background comparisons
  were byte-identical.
- All 36 complete GSI diagnostic files at 1530 UTC
  were byte-identical.

The final 1530-1545 UTC integrated cycling experiment
completed all 36 members in both experiment directories,
including radar-based additive noise, boundary updates,
WRF integration, and next-cycle background publication.

### 12.4 Explained metadata and diagnostic differences

#### Ensemble mean metadata

The original and inflated ensemble means at 1515 and
1530 UTC had identical raw variable values.

Their whole-file differences were confined to the
following global NetCDF attributes:

- history
- history_of_appended_files

These attributes contain execution timestamps generated
by the NCO ncea and ncks commands.

The provenance metadata is preserved.

#### Historical EnKF NetCDF metadata

A separate historical EnKF comparison using archived
legacy GSI diagnostics and compatible inflation inputs
found all 11,640 member-variable arrays to be bitwise
identical across the 36-member ensemble.

The whole-file differences were attributed to the
description and units attributes of XTIME.

Synchronizing only these attributes in independent
validation copies produced byte-identical files for
all 36 members. Original files were not modified.

#### CWP diagnostic column 24

The controlled GSI comparisons identified 108 differing
column-24 values at 1500 UTC and 36 at 1515 UTC.

No column-24 differences occurred at 1530 UTC.

Column 24 was not explicitly referenced by the inspected
EnKF conventional observation reader. The subsequent
controlled EnKF experiments produced byte-identical
analysis and state outputs for all 36 members at each
of the three cycles.

### 12.5 Independent legacy executable sensitivity

At 1500 and 1515 UTC, controlled boundary-update and
WRF executable comparisons produced byte-identical
outputs for all 36 members when supplied with identical
initial and boundary conditions and namelists.

A separate 1515 UTC additive-noise executable comparison
used identical input files, perturbation parameters,
radar locations, and random seeds.

Results:

- 33 of 36 perturbed initial-condition files were
  byte-identical.
- Members 1, 10, and 26 each differed at one QVAPOR
  grid point.
- The maximum absolute QVAPOR difference was
  9.094947017729282e-13 kg/kg.
- No other variable or metadata differences were found
  in the three affected files.

Independent legacy boundary-update and WRF integration
of the three affected members produced identical output
for member 26, but differences remained for members
1 and 10 at 1530 UTC.

These results demonstrate sensitivity to very small
initial-condition perturbations. Some localized WRF
differences were appreciable despite small domain-wide
errors.

Independent propagation of these differences through
the subsequent 1530 UTC analysis and 1545 UTC background
has not yet been evaluated.

### 12.6 Scientific validation conclusion

The converted four-step NCO workflow successfully
executed three consecutive DA cycles on Ursa.

Controlled GSI/EnKF experiments demonstrated exact
EnKF analysis and state reproducibility for all
108 member analyses and 12 state files.

Controlled WRF cycling demonstrated exact next-cycle
background reproducibility for all 108 member
comparisons.

These results support the reproducibility of the
converted workflow under the documented controlled
scientific inputs and runtime settings.

They do not establish unconditional end-to-end
byte-for-byte identity with an independently executed
historical legacy workflow.

Additional validation with other domains, cases,
observation combinations, and independent legacy
additive-noise propagation remains appropriate.

### 12.7 Validation experiment inventory

| Experiment | Purpose |
|---|---|
| E4.47 | Historical EnKF all-variable and metadata audit |
| E4.48 | 1500 UTC full-ensemble GSI comparison |
| E4.49 | 1500 UTC controlled EnKF comparison |
| E4.50 | 1500-1515 UTC boundary update and WRF cycling |
| E4.51 | 1515 UTC background, GSI, and EnKF comparison |
| E4.52 | Independent additive-noise executable comparison |
| E4.53 | Controlled boundary-update comparison |
| E4.54 | Controlled WRF executable comparison |
| E4.55 | Integrated 1515-1530 UTC WRF cycling |
| E4.56 | Independent legacy additive-noise propagation |
| E4.57 | 1530 UTC background preparation and metadata audit |
| E4.58 | 1530 UTC full-ensemble GSI comparison |
| E4.59 | 1530 UTC EnKF analysis and state comparison |
| E4.60 | Integrated 1530-1545 UTC WRF cycling |
