# Full-ensemble IC/BC reproduction and validation

## 1. Experiment

- Platform: NOAA Ursa.
- Initialization: 2026110215.
- Regional domain: CSP.
- Validation dates: 2026-12-30 and 2026-12-31.
- Initial-condition ensemble: 36 members.
- Boundary-condition ensemble: 18 members.
- Reference: cb-WoFS WOFSRun20261102-145647d1.
- RUN1: original HPC workflow.
- RUN2: corrected HPC workflow.
- Workflow baseline: PR #14, commit 2c89d7f,
  plus the validated GEFS preprocessing corrections.

## 2. Complete retrospective input inventory

| Input category | Validated files |
|---|---:|
| HRRRDAS | 36 |
| HRRRGES_SFC | 1 |
| GEFS pgrb2a | 198 |
| GEFS pgrb2b | 198 |
| HRRR native-level | 26 |
| HRRR pressure-level | 26 |
| SST | 1 |
| Total | 486 |

All 486 input files passed verification.
449 were the same underlying files and 37 were
verified identical copies.

## 3. GEFS preprocessing correction

The initial BC_PREP workflow used only GEFS pgrb2b.
Although UNGRIB and METGRID completed, all 198 METGRID
products contained only 22 atmospheric levels and three
soil levels. ST000010 and SM000010 were absent.

The corrected workflow stages and combines the
complementary pgrb2a and pgrb2b products for every
member and forecast hour.

The corrected METGRID products contain 32 atmospheric
levels, four soil levels and all eight required soil
temperature and moisture fields.

METGRID output is checked for structural scientific
completeness. REAL also checks compatibility with the
configured namelist before execution.

The member 01 recovery comparison against the validated
B09 reference found 89/89 identical METGRID variables
and 365/365 identical REAL variables.

## 4. Full-ensemble workflow validation

| Stage | Validated products |
|---|---:|
| IC_PREP members | 36/36 |
| GEFS UNGRIB | 198/198 |
| GEFS METGRID | 198/198 |
| GEFS REAL | 198/198 |
| GEFS ensemble mean | 11/11 |
| HRRR boundary perturbations | 396/396 |
| Regional IC UNGRIB | 36/36 |
| Regional BC UNGRIB | 396/396 |
| Regional IC METGRID | 36/36 |
| Regional BC METGRID | 396/396 |
| Regional REAL IC | 36/36 |
| Regional REAL BC | 18/18 |

The 18 GEFS members cover 11 three-hourly valid times
from 2026-11-02 12 UTC through 2026-11-03 18 UTC.

Regional boundary forcing covers 22 hourly valid
times from 2026-11-02 15 UTC through 2026-11-03 12 UTC.

The published REAL boundary files contain 21 time
records from 2026-11-02 15 UTC through
2026-11-03 11 UTC.

All 54 regional REAL products passed validation.
No IC member had an entirely zero CANWAT field.

## 5. Geographical dataset validation

The missing CANFRA, CLAYFRAC, EROD and IMPERV fields
were recovered by completing the geographical dataset.

All 82 GEOGRID variable arrays matched the original
cb-WoFS GEOGRID product exactly. All 78 previously
validated variables remained unchanged.

See geogrid_cbwofs_parity.md for dataset sources,
checksums, and configuration requirements.

## 6. Three-way scientific comparison

RUN1 and RUN2 were compared against cb-WoFS using
a common comparison scope where applicable.

| Comparison metric | Result |
|---|---:|
| Three-way file triplets | 432 |
| RUN2 extension comparison pairs | 54 |
| Comparison task receipts | 108/108 |
| Pair coverage rows | 918 |
| Scientific metric rows | 255636 |
| Improved common-scope field results | 244 |
| IDENTICAL_BOTH field results | 472 |
| Improved member-field results | 6120 |
| IDENTICAL_BOTH member-field results | 14208 |
| Degraded member-field results in evaluated common scope | 0 |

Comparison execution completed successfully.
These results demonstrate improvement relative to
RUN1 within the evaluated common scope. They do not
establish unrestricted exact IC/BC equivalence.

## 7. Remaining scientific exceptions

- Smoke and associated aerosol boundary processing
  are outside the current WoFS v1.0 workflow scope.
- cb-WoFS contains nonzero aerosol boundary fields
  that are not reproduced by the current workflow.
- REAL radiation physics metadata still differs for
  some members. This must be distinguished from
  numerical differences in the compared variables.
- Observation equivalence, GSI/EnKF cycling, forecast
  and post-processing equivalence require separate
  validation.

## 8. Validated regional Slurm resources

| Stage | MPI tasks | Memory | Walltime | Partition | QOS |
|---|---:|---|---|---|---|
| UNGRIB IC | 1 | 16G | 00:30:00 | u1-compute | batch |
| UNGRIB BC | 1 | 16G | 01:00:00 | u1-compute | batch |
| METGRID IC | 12 | 60G | 00:30:00 | u1-compute | batch |
| METGRID BC | 1 | 128G | 00:30:00 | u1-compute | batch |
| REAL IC | 1 | 30G | 00:30:00 | u1-compute | batch |
| REAL BC | 1 | 24G | 00:30:00 | u1-compute | batch |

Regional METGRID jobs 30858091 and 30858092 and
REAL jobs 30859360 and 30859425 completed successfully
for all 108 member tasks.

Production runs should use SENDCOM=YES and KEEPDATA=NO.
The resource validation applies to this CSP case;
other domains and concurrent workloads may require
additional resource assessment.

## 9. Automated regression tests

| Category | Passed |
|---|---:|
| BC_PREP configuration | 87/87 |
| BC soil profile validation | 8/8 |
| GEOGRID configuration | 6/6 |
| Forecast configuration | 9/9 |
| Forecast publication | 14/14 |
| GEFS preprocessing | 12/12 |
| Total | 136/136 |

The new GEFS regression tests verify complete
retrospective staging, missing input rejection,
repeat staging, METGRID structural completeness
and REAL namelist compatibility.

## 10. Reproducibility and validation evidence

RUN2 validation artifacts are maintained on Ursa.

RUN2 experiment root:

    /scratch3/NCEPDEV/stmp/Jianping.Huang/wofs_validation/2026110215/CSP/reproduction/run2_cbwofs_parity

Published regional IC/BC products:

    /scratch3/NCEPDEV/stmp/Jianping.Huang/wofs_validation/2026110215/CSP/reproduction/run2_cbwofs_parity/COM/wofs/v1.0/wofs.20261102/15/CSP/REAL

Full-ensemble scientific comparison reports:

    /scratch3/NCEPDEV/stmp/Jianping.Huang/wofs_validation/2026110215/CSP/reproduction/run2_cbwofs_parity/comparison/icbc/results/run33.hw0du4b5

Regression logs:

    /scratch3/NCEPDEV/stmp/Jianping.Huang/wofs_validation/2026110215/CSP/reproduction/run2_cbwofs_parity/VALIDATION/PR14_REGRESSION

These are validation locations, not permanent
operational dependencies. Reviewer access and
long-term retention must be verified separately.
