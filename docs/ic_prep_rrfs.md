# WoFS IC_PREP_RRFS on Ursa

This separate development path accepts restored CONUS_buffered IC subsets for the 14 UTC F01 forecast valid at 15 UTC. It does not download data, call UPP, change HRRRDAS, or run UNGRIB, METGRID or REAL.

| Layer | Responsibility |
|---|---|
| workflow/shell/ic_prep_rrfs/jwofs_ic_prep_rrfs.sh | Select date, members and runtime. Check or submit a Slurm array. |
| J-jobs/JWOFS_IC_PREP_RRFS | Resolve one member and its paths, lock destination and manage scratch. |
| scripts/jwofs/exwofs_ic_prep_rrfs.sh | Verify source checksums, encode, validate and publish. |
| ush/rrfs_ic/ | Preflight, FV3 restart reader, ecCodes encoder, publication. |

## Replay the reference case

Use the login shell and Python setup from pilot 29001686. Run from the worktree root.

```bash
launcher=workflow/shell/ic_prep_rrfs/jwofs_ic_prep_rrfs.sh
export RRFS_REFERENCE=/scratch3/NCEPDEV/stmp/$USER/rrfs_ic_trials/29001686
bash "$launcher" 2026121215 1 check
bash "$launcher" 2026121215 1 submit
```

Check the log under $DATAROOT/logs/2026121215/rrfs_ic_JOBID_1.log for REFERENCE_BITWISE_PASS and IC_PREP_RRFS_PASS. The optional comparison reads five GRIB2 files before publication. Unset RRFS_REFERENCE before processing other members.

```bash
unset RRFS_REFERENCE
bash "$launcher" 2026121215 all check
# Use a fresh output root for a new complete array to avoid repeated m001.
export RRFS_COMOUT=/scratch3/NCEPDEV/stmp/$USER/rrfs_ensemble/2026121215/IC_PREP_RRFS
RRFS_CONCURRENCY=5 bash "$launcher" 2026121215 all submit
```

The default action is check. It checks manifests and file presence. Each running task verifies the bytes. Use run for one member inside a compute allocation. The all selection runs members 1 through 30. A single member submission also uses a Slurm array. No completed member is overwritten. Use a new destination or submit individual missing members. A completed member is not evidence of a complete ensemble.

## Settings

The launcher loads versions/build.ver, eccodes/2.34.0. Use RRFS_ENV=inherited for an already configured runtime. PYTHON_BIN overrides WOFS_PYTHON. The default Python comes from WOFS_BASE, defaulting to the sibling wofs-workflow-gsi-enkf-final under /scratch3/NCEPDEV/wofs/$USER. RRFS_PYLIB defaults to the existing rrfsdas_util/python_libs. Use the pilot dependencies in sorc/requirements_rrfs_ic.txt.

RRFS_ROOT defaults to /scratch3/NCEPDEV/wofs/$USER/wofs_input/rrfs/v1.0. Inputs are enkfrrfs.YYYYMMDD/14/{fix,mNNN,extra/mNNN}. RRFS_SCRATCH sets DATAROOT, default /scratch3/NCEPDEV/stmp/$USER/rrfs_ic_trials. RRFS_COMOUT overrides the per-cycle COMOUT and must be unique to the cycle. Default COMOUT is $DATAROOT/com/wofs.YYYYMMDD/15/IC_PREP_RRFS. RRFS_ACCOUNT, RRFS_PARTITION, RRFS_TIME and RRFS_MEM default to wofs, u1-compute, 04:00:00 and 32G. Set KEEPDATA=YES to retain successful work directories. Failed runs leave DATA for diagnosis. For direct J-job execution provide the launcher's exported environment and MEMBER.

Each COMOUT/mNNN contains parts/GRIBFILE.AAA through AAE, Vtable, SHA256SUMS and IC_PREP_RRFS_SUCCESS. The marker means technical validation only. The separate output avoids the HRRRDAS single-file WPS loader. Use feature/wps-rrfs to consume the five GRIB2 files. Do not mix it into operational COM.

## Validation scope

Run python3 tests/rrfs_vertical_test.py with the converter dependencies. The test uses a tiny synthetic grid and real GRIB2 encoding. On Ursa check all 938 input messages, 65 model levels for 14 variables, and nine depths for each soil field. The experimental nearest-neighbor remap, pressure and height reconstruction, wind orientation, moisture units and soil interpretation still need scientific review. PMSL, explicit SNOWH and both 10 m wind components remain absent in the encoded GRIB2. Do not infer scientific validity from an intermediate SNOWH field or from a successful byte comparison.
