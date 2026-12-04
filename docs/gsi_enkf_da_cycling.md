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
| Slurm DA controller | workflow/shell/da/ |
| GSI/EnKF launchers | workflow/shell/gsi_enkf/ |
| WRF cycling launchers | workflow/shell/wrf/ |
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
DA controller and downstream processing components.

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
| Controller | 1 | 1 | 1 | 2G | 02:00:00 |
| Background mean | 1 | 37 | 1 | 64G | 00:10:00 |
| Initial inflation | 1 | 36 | 1 | 64G | 00:05:00 |
| Prior inflation | 1 | 36 | 1 | 300G | 00:10:00 |
| Inflated mean | 1 | 37 | 1 | 64G | 00:10:00 |
| GSI observer/member | 1 | 2 | 2 | 16G | 00:15:00 |
| EnKF | 1 | 36 | 1 | 300G | 00:30:00 |
| GRID_REFL | 1 | 1 | 1 | 4G | 00:05:00 |
| WRF cycling/member | 1 | 128 | 1 | 2G/CPU | 00:10:00 |

Background mean resources depend on ensemble size plus one.
Inflation resources depend on ensemble size.

The inflated mean stage uses the background mean
resource configuration.

GSI observer and WRF cycling resource values are per
ensemble-member job.

EnKF uses 36 MPI tasks on one compute node, not 36 nodes.

The WRF forecast resource configuration is provisional
until forecast integration is completed.

## 7. DA workflow processing

The following table summarizes the principal processing
stages. Conditional branches and exact execution order
are controlled by scripts/exwofs_da_cycling.sh.

| Stage | Main inputs | Main outputs | Executable or utility |
|---|---|---|---|
| Background preparation | Initial conditions or previous cycling forecast | Ensemble backgrounds | prepare_da_background.sh |
| Background mean | Ensemble backgrounds | Ensemble mean | average_netcdf_files_parallel.x |
| Initial inflation | Initial ensemble state | Initial inflation state | init_inf |
| Prior inflation | Previous inflation and current background | Inflated prior state | prior_inf |
| Inflated mean | Inflated ensemble | Inflated ensemble mean | average_netcdf_files_parallel.x |
| GSI observer | Backgrounds, observations, FIX | Observation diagnostics | wofs_gsi |
| EnKF | Ensemble backgrounds and observation diagnostics | Ensemble analyses and updated inflation/bias state | wofs_enkf |
| GRID_REFL | Radar observations and model geometry | Gridded reflectivity | grid_refl_obs_gsi.exe |
| Boundary update | Analysis and boundary conditions | Updated WRF boundaries | update_wrf_bc.exe |
| Additive noise | Model state and gridded reflectivity | Perturbed model state | add_pert_where_high_refl.exe |
| WRF cycling | Prepared ensemble states and boundaries | Next-cycle ensemble backgrounds | wrf.exe |

Initial inflation is used when initializing the applicable
inflation state.

Subsequent cycles consume the appropriate prior state.

The DA controller manages child job dependencies, checks
job completion, and protects existing published products.

EnKF state publication includes the analyzed ensemble,
inflation state, and satellite bias state.

## 8. Reviewer execution

### 8.1 Dry-run validation

After generating the runtime configuration:

    export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"

    DA_DRY_RUN=YES \
        bash workflow/shell/da/submit_da_cycling.sh \
        "$RUNTIME_CONFIG" \
        202611021500 \
        202611021530

Alternatively, use automatic configuration discovery:

    DA_DRY_RUN=YES \
        bash workflow/shell/da/submit_da_cycling.sh \
        --domain CSP \
        202611021500 \
        202611021530

The expected schedule contains three analysis times:

    202611021500
    202611021515
    202611021530

The current DA controller requires PRIOR_INF=1.

### 8.2 Scientific configuration review

Before computational execution, review:

- GSI namelists and observation selection.
- ABI input availability and CRTM coefficients.
- EnKF namelists and adaptive inflation configuration.
- Auxiliary ozone and precipitation FIX files.
- WRF cycling namelists and boundary conditions.

The acceptance launcher sets explicit scientific
confirmation flags for the reference development case.

These flags are not substitutes for scientific review
or operational approval.

### 8.3 Isolated three-cycle acceptance

The reference acceptance launcher is:

    ush/run_csp_da_acceptance.sh

After confirming the retrospective inputs, scientific
configuration, and available Slurm allocation:

    export DA_CONTROLLER_ACCOUNT=wofs
    export DA_CONTROLLER_PARTITION=u1-compute

    bash ush/run_csp_da_acceptance.sh

The launcher creates an isolated acceptance directory
and copies the generated runtime configuration.

The copied configuration uses a separate DA_COM_DIR
to protect existing DA products.

Expected submission marker:

    CSP_DA_ACCEPTANCE_SUBMISSION_SUCCESS

This marker indicates successful submission only.

### 8.4 General DA submission interface

For an explicitly selected runtime configuration:

    bash workflow/shell/da/submit_da_cycling.sh \
        "$RUNTIME_CONFIG" \
        202611021500 \
        202611021530

For automatic domain configuration discovery:

    bash workflow/shell/da/submit_da_cycling.sh \
        --domain CSP \
        202611021500 \
        202611021530

Use the isolated acceptance launcher for reviewer testing
when existing DA products must be protected.

Do not submit both interfaces for the same test.

## 9. Monitoring and acceptance criteria

Monitor jobs using:

    squeue -u "$USER"

    sacct -X -j JOBID \
        --format=JobID,JobName%30,State,ExitCode,Elapsed

Check controller logs, child job logs, and the isolated
acceptance output directory.

The reference acceptance requires:

- All three scheduled analysis cycles completed.
- All required child jobs completed successfully.
- All 36 analyzed ensemble members present and readable.
- Required next-cycle backgrounds present and readable.
- Inflation state successfully published.
- Satellite bias state successfully published.
- No incomplete output accepted as a successful product.
- Existing reference DA products preserved.

Published inflation and satellite bias state includes
the applicable files:

    prior_inf_d01.1
    satbias_ang.out
    satbias_out.int

A successful controller submission alone is insufficient
to establish computational acceptance.

## 10. Development validation and limitations

The three-cycle CSP development acceptance was completed
on NOAA Ursa for the reference case 2026110215.

The subsequent centralized resource integration was
reviewed using source-level and static validation.

A new complete computational regression of the final
staged revision has not been performed.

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
