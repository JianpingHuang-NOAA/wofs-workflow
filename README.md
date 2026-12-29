# WoFS Workflow

Warn-on-Forecast System (WoFS) v1.0 workflow for
NOAA/NWS/Office of Modeling and Development (OMD).

## Reference Workflow

https://github.com/NOAA-EMC/rrfs-workflow

## Development Platform

NOAA RDHPCS Ursa

## Workflow Components

1. IC_PREP - Initial-condition preparation
2. BC_PREP - Boundary-condition preparation
3. DOMAIN_SETUP - Create a radar site list file, set up domain(s)
4. WPS - WRF Preprocessing System
5. OBS-PREP - Radar (DBZ & VR) and satellite (CWP) preparation for DA
6. GSI/EnKF - Data assimilation
7. FCST - WRF forecast
8. POST - Postprocessing
9. PLOT - Visualization

## Development Strategy

The workflow will be developed incrementally:

- Phase 1: IC_PREP and BC_PREP
- Phase 2: DOMAIN SETUP, WPS and OBS_PREP
- Phase 3: GSI/EnKF and FCST
- Phase 4: POST and PLOT
- Phase 5: End-to-end testing and validation

## Repository Structure

- jobs/ - NCO-style J-job scripts
- scripts/ - Component execution scripts
- ush/ - Shared utilities
- parm/ - Configuration files and namelists
- fix/ - Static model data and references
- sorc/ - Source dependencies and build infrastructure
- ecf/ - ecFlow workflow definitions
- modulefiles/ - Platform-specific environments
- versions/ - Software dependency versions
- tests/ - Regression tests
- docs/ - Documentation

## Current Status

Under development. Not operationally validated.

Initial implementation focuses on IC_PREP and BC_PREP.

WPS has passed compilation and selected runtime tests on Ursa.
Comprehensive numerical validation remains pending.

GSI/EnKF and WRF cycling have been integrated, and the
three-cycle CSP development acceptance has been completed.
The 18-member WRF forecast workflow has been integrated and tested
on Ursa. POST summary, swath, WEB and plotting processing have been
integrated and tested on Ursa for selected CSP forecast cycles.

A full Slurm run of all four POST steps through the unified submission
script, and complete end-to-end workflow acceptance, remain pending.

## GSI/EnKF DA Cycling

The GSI/EnKF data assimilation and WRF cycling workflow
has been integrated into the WoFS v1.0 NCO-style workflow.

The implementation includes:

- Centralized DOMAIN_SETUP runtime configuration.
- Centralized computational resource configuration.
- Ensemble background preparation and adaptive inflation.
- GSI observation processing and EnKF analysis.
- Radar reflectivity gridding.
- WRF boundary updates and additive noise.
- Short WRF cycling integrations.
- Four NCO-style stages under `workflow/shell/gsi-enkf/`.
- Common observation preparation and configurable `KEEPDATA=YES/NO`.
- Direct Slurm dependencies via optional `ush/run_da_cycling.sh`.

### Development validation

| Parameter | Value |
|---|---|
| Platform | NOAA Ursa |
| Reference case | 2026110215 |
| Domain | CSP |
| Ensemble members | 36 |
| DA interval | 15 minutes |
| Analysis cycles | 1500, 1515, 1530 UTC |
| EnKF MPI tasks | 36 |
| WRF cycling MPI tasks/member | 128 |

The three-cycle CSP development acceptance was completed
before the final centralized resource integration.

Subsequent resource integration was reviewed through
source-level and static validation.

The four-step refactoring requires a new integrated Ursa acceptance and performance comparison. The implementation remains under development and is not operationally validated.

### Documentation and reviewer instructions

See [GSI/EnKF DA Cycling](docs/gsi_enkf_da_cycling.md)
for build instructions, FIX provisioning, configuration,
computational resources, retrospective input requirements,
workflow execution, and acceptance criteria.


## POST Ensemble Summary Processing

The WoFS v1.0 POST summary workflow supports:

- A pinned external POST source repository.
- An independent, workflow-owned Python environment.
- Lock-based dependency installation on Ursa.
- Locally compiled CAPE diagnostics.
- Parallel hourly processing of 18-member WRF forecasts.
- Six-hour forecasts initialized on the hour.
- Three-hour forecasts initialized on the half-hour.
- Optional numerical comparison against reference summary products.
- Verified publication to the standard WoFS COM directory.
- Independent summary product quality control.

### Installation

After checking out the pinned POST external, run:

    bash sorc/build.sh --post
    bash sorc/build.sh --post-check

These commands install or validate the independent POST environment
without modifying the existing executable build procedure.

### Development validation

The November 2, 2026 CSP case demonstrated exact decoded numerical
agreement for 13,090 variable comparisons across 110 summary files.

Independent clean and lock-based installations also reproduced all
1,547 variable comparisons for a first-hour forecast regression.

These results establish workflow reproducibility for the tested
summary products. Known scientific limitations, including nonphysical
reference cloud-top temperature values, require further investigation.

### Documentation and reviewer instructions

- [POST summary workflow](docs/post_summary.md)
- [POST summary validation](docs/post_summary_validation.md)


## Swath postprocessing

The NCO-style swath workflow generates continuous SWT,
30-minute and 60-minute discrete swath products from
validated ensemble summary files.

The workflow supports optional COM publication,
checksum verification, non-overwrite protection,
completion receipts and publication restart.

Three-hour and six-hour scientific processing have
passed development validation on Ursa. Integrated
three-hour COM publication produced 71 bit-for-bit
identical reference products and 923 identical
numerical variable comparisons.

See [WoFS swath postprocessing](docs/post_swath.md)
for execution instructions, validation results and
known limitations.

## WEB postprocessing

The NCO-style WEB workflow generates interactive
web-viewer NetCDF products from validated ensemble
summary and swath files.

Integrated SUMMARY, SWATH and WEB processing passed
nine-cycle CSP production acceptance on Ursa.

The validation generated 2,040 NetCDF products and
27 verified publication receipts across nine cycles.

The final optimized workflow averaged approximately
20 minutes for six-hour forecasts and 14 minutes
19 seconds for three-hour forecasts.

See [WoFS WEB postprocessing](docs/post_web.md)
for execution instructions, validation results
and known limitations.

## PLOTTING postprocessing

The NCO-style PLOTTING workflow integrates the native
cb-WoFS plotting driver using the shared POST runtime
configuration and dedicated Python environment.

All eight plotting families are enabled by default:
domain, timestep, member, paintball, swath, severe,
hourly and qpf.

PLOTTING requires validated SUMMARY and SWATH products
and does not depend on WEB products.

Extended validation on Ursa completed all 21 R04C CSP
forecast cycles from 202611021700 through 202611030300,
producing 249,254 published PNG files, including shared
domain maps across two dates.

Exact filename inventories, PNG integrity, checksums,
publication receipts and temporary DATA cleanup are
validated by the workflow.

See [WoFS PLOTTING postprocessing](docs/post_plotting.md)
for configuration, execution, publication, regression
tests and validation limitations.

### Integrated POST workflow

For pull request reviewers, see the
[POST Workflow Reviewer Guide](docs/post_workflow_reviewer.md)
for the implementation overview, recommended review
sequence, reproducible regression tests and validation
scope.

The operational launcher directory contains four jobs:

- workflow/shell/post/jwofs_post_summary.sh
- workflow/shell/post/jwofs_post_swath.sh
- workflow/shell/post/jwofs_post_web.sh
- workflow/shell/post/jwofs_plotting.sh

Developer submission and recovery controllers reside
under tests/.

For developer testing, configure POST_WORK, FCST_COM_DIR,
POST_COM_DIR and PLOT_GEO, then submit a new forecast
cycle using:

    SENDCOM=YES KEEPDATA=NO bash tests/submit_post.sh YYYYMMDDHHMM

Use a fresh destination and submission workspace.

The controller submits parallel hourly SUMMARY tasks,
integrated SUMMARY publication and SWATH using Slurm
dependencies.

WEB and PLOTTING are submitted independently after
successful SWATH publication.

FINAL_JOB depends on successful completion of both
WEB and PLOTTING.

POST_COM_DIR points to the regional COM POST directory.
PLOT_GEO points to the corresponding WPS GEOGRID file.

The unified four-component submission controller has
passed mocked dependency and submission regression
tests. Full integrated Slurm execution remains a
subsequent acceptance activity.

See [POST workflow integration and validation](docs/post_workflow_validation.md)
for production results, resource configuration and limitations.

Independent NCO scheduler initialization and operational
acceptance remain subsequent integration activities.
