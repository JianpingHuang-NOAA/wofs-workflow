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
FCST, POST, and PLOT integration and testing remain pending.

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
- Explicit cycle-dependent observation selection.
- Validated observation snapshots.
- PREPBUFR and OKMesonet observation handling.
- ABI G16 observation and diagnostic consistency.
- Configurable `KEEPDATA=YES/NO`.
- Direct Slurm dependencies via optional `ush/run_da_cycling.sh`.

### Development validation

See the [RUN240 scientific validation](docs/run240_da_validation.md) for the updated GSI/EnKF evaluation against cb-WoFS.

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
