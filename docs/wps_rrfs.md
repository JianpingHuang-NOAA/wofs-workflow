# RRFSDAS WPS acceptance branch

Use feature/wps-rrfs based on 5a239ce. This patch does not require the IC branch's code. The branches exchange five ordered GRIB2 files, a Vtable, checksums and IC_PREP_RRFS_SUCCESS under RRFS_IC_DIR/m001 (through m030). The optional selector WPS_IC_SOURCE=RRFSDAS applies only to IC. HRRRDAS remains the default. BC stays unchanged. Launch only members 1 through 30. This patch does not reconfigure the 36-member DA or workflow scheduler.

For the 938-record CSP packing trial, export RRFS_SINGLE_GRIB with the absolute path to the integrated member file inside the packing directory. Its matching .sha256 and Vtable must be alongside it. This overrides RRFS_IC_DIR for RRFSDAS IC only. Use a separate submission per member. The loader checks member filename, size, checksum and Vtable. UNGRIB and the intermediate inventory check valid time and field coverage. Unset RRFS_SINGLE_GRIB for the five-part input.

Run the synthetic loader test with the WoFS Python interpreter and tests/rrfs_wps_test.py. For Ursa submit from this repository root with sbatch util/rrfs_wps_csp.sbatch /absolute/path/to/CSP. Supply the December 12 2026 15 UTC CSP domain directory containing realtime.cfg.20261212.CSP and WPS/GEOGRID including GEOGRID_SUCCESS, geo_em.d01.nc and namelist.wps. Use an isolated COM root for any subsequent experiment. The script uses the existing WPS ex-scripts with the baseline runtime and a separate output directory. Inspect rrfs_wps_JOBID.log and the wps_JOBID/real/namelist.input file.

The experimental target is 65 hybrid mass levels and one surface slot, nine soil depths, unchanged WRF e_vert and eta levels. The checks reject missing fields, implausible pressure, nonmonotonic atmospheric pressure/height and inadequate model-top coverage. The source surface is excluded from the monotonicity test. The acceptance run stops after rendering the REAL namelist. It does not execute real.exe. Inspect surface winds, PMSL, snow, hydrometeors, pressure and winds before a scientific REAL run. The intermediate HGT must appear as GHT in met_em. Treat any mismatch as a failed acceptance test. Keep HRRRDAS and RRFSDAS in separate COM roots.

## RRFSDAS 940-record ensemble validation

This experimental workflow supports evaluation of RRFSDAS
initial conditions for WRF-GSI-based WoFS v1.0.

### Validated configuration

- Initialization: 2026121215 UTC
- RRFSDAS cycle: 2026121214 F01
- Domain: CSP
- Horizontal resolution: 3 km
- Grid dimensions: 301 x 301 staggered
- Ensemble size: 30
- GRIB2 records per member: 940
- Atmospheric input levels: 65
- METGRID levels: 66
- Soil levels: 9
- WRF vertical levels: 51 staggered
- Model top: 2000 Pa
- IC_PREP commit: a0c6ad6

### Surface fields

The 940-record configuration includes experimental
F10M-derived 10-meter winds using the lowest FV3 core
atmospheric wind components.

The experimental REAL launcher sets sfcp_to_sfcp = .true.
because the RRFSDAS product omits sea-level pressure.
Explicit snow depth is also omitted.

Independent scientific validation of wind orientation
and surface initialization remains pending.

### Ensemble execution

The following utilities support experimental validation:

- util/rrfs_wps_940_csp.sbatch
- util/rrfs_wrfinput_qc.sbatch

The ensemble launcher processes members 1 through 30
through UNGRIB, METGRID and REAL.

Member output products under WPS_RUN include:

- memNN/real/wrfinput_d01
- memNN/real/wrfinput_d01.sha256
- memNN/real/REAL_SUCCESS

### Validation results on Ursa

- IC_PREP job 29037281 completed for 30 members.
- WPS jobs 29038689 and 29038831 passed all 30 members.
- Numerical QC job 29039734 passed.
- WPS configuration loader regression tests passed.

### Operational compatibility

HRRRDAS remains the default operational IC source.
RRFSDAS processing requires explicit experimental selection.

The RRFSDAS configuration is intended for research
evaluation. Data assimilation and forecast impact
validation remain outstanding.
