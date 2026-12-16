# CSP summary validation on Ursa

The November 2, 2026 case used 18 forecast members, a 300 by 300 grid and
five-minute output. These results cover ALL summaries only.

| UTC | Test | Files | Result | Slurm jobs |
|---|---|---:|---|---|
| 1700 | Parallel versus single-job reference | 73 | 8,687 variable pairs matched | 29158677–29158679 |
| 1830 | Direct parallel versus earlier staged parallel run | 37 | 4,403 variable pairs matched | 29167097–29167099 |
| 1700 and 1830 | Isolated publication | 110 | Both checksum checks passed | 29175309–29175310 |
| 1900 | Integrated workflow to standard COM | 73 | Inventory and publication passed | 29175511–29175513 |
| 1930 | Integrated workflow to standard COM | 37 | Inventory and publication passed | 29175514–29175516 |

The earlier parallel trials compared decoded values, masks, dimensions
and dtypes. Matching NaNs compare equal. Attributes and byte identity
were outside scope. The integrated 1900 and 1930 trials had no numerical
reference. Longest hourly task plus finalization and publication was
9 min 30 s and 8 min 33 s respectively, excluding scheduler delays.

## Independent diagnostic check

With HOMEwofs, POST_WORK and POST_COM_DIR exported, run.
The QC job selects the workflow-owned POST Python environment.

    qc=$(mktemp -d "$POST_WORK/qc.1900.XXXXXXXX")
    sbatch --export=ALL --output="$qc/qc.log" --error="$qc/qc.err" \
        workflow/shell/post/check_post_summary.sbatch \
        --directory "$POST_COM_DIR/20261102/summary_files/1900" \
        --cycle 202611021900 --expected 73 --output "$qc"

Use 37 files for 1930. Review qc_summary.json, variable_statistics.csv,
errors.txt and warnings.txt. Exit 0 means pass, 1 means errors and 2
with POST_SUMMARY_QC_REVIEW_REQUIRED means warnings requiring review.
Slurm can report the latter as FAILED. Ranges are diagnostic and depend
on field units. Investigate the reported divide-by-zero warning in the
dewpoint calculation at wofs/post/wofs_cbook.py line 541. Agreement
between runs does not establish physical validity.

## Published summary product quality control

Independent diagnostic checks were completed on Ursa for the
November 2, 2026 CSP case using 18 forecast members.

| Initialization | 1900 UTC | 1930 UTC |
|---|---:|---:|
| Slurm job | 29176686 | 29176687 |
| Forecast duration | 6 hours | 3 hours |
| Expected files | 73 | 37 |
| Validated files | 73 | 37 |
| Variable checks | 8687 | 4403 |
| NaN values | 0 | 0 |
| Infinite values | 0 | 0 |
| Masked values | 0 | 0 |
| Outside diagnostic ranges | 0 | 0 |
| Errors | 0 | 0 |
| Warnings | 0 | 0 |
| Elapsed time | 3m 41s | 1m 56s |
| Result | PASS | PASS |

All 110 published ALL products passed the implemented QC checks.
The 13090 variable checks detected no nonfinite or masked values.
All fields subject to diagnostic range checks passed.

These results establish product integrity for the tested cases.
Independent meteorological evaluation remains outside the scope
of these workflow acceptance tests.


## Independent POST environment validation

The POST summary workflow was migrated from the reference Python
environment to a workflow-owned Conda environment on Ursa.

The final configuration excludes WRF-Python to reproduce the reference
runtime behavior. The external POST source and MontePython source
revisions are pinned.

### Full-cycle numerical regression

| Initialization | 1700 UTC | 1830 UTC |
|---|---:|---:|
| Forecast duration | 6 hours | 3 hours |
| Ensemble members | 18 | 18 |
| Summary files | 73 | 37 |
| Variable comparisons | 8687 | 4403 |
| Identical variable comparisons | 8687 | 4403 |
| Different variable comparisons | 0 | 0 |
| Hourly array job | 29184528 | 29184531 |
| Finalization job | 29184529 | 29184532 |
| Comparison job | 29184530 | 29184533 |
| Longest hourly task | 4m 20s | 4m 23s |
| Result | PASS | PASS |

All 13,090 variable comparisons across 110 summary files matched
the reference decoded values and masks. File attributes and byte-level
NetCDF identity were outside the comparison scope.

### Independent installation regression

| Test | Clean installation | Lock-based installation |
|---|---:|---:|
| Installation time | 5m 10.930s | 4m 1.572s |
| Forecast initialization | 1700 UTC | 1700 UTC |
| Forecast leads | 0-60 min | 0-60 min |
| Summary files | 13 | 13 |
| Variable comparisons | 1547 | 1547 |
| Different comparisons | 0 | 0 |
| Hourly job | 29186188 | 29186605 |
| Comparison job | 29186189 | 29186606 |
| Result | PASS | PASS |

Both independent installations were created without copying an existing
Python environment or compiled POST installation. Installation timing
may benefit from cached package downloads.

The lock-based installation reproduced all 273 recorded Conda package
builds, with no missing or additional packages. Its Pip inventory
matched the earlier clean installation.

The clean installation used approximately 2.5 GB for the Python
environment and 340 MB for the compiled POST installation.

## Centralized build acceptance

The following centralized build commands were validated:

- sorc/build.sh --post
- sorc/build.sh --post-check
- sorc/build.sh --status
- sorc/build.sh --help

Both POST commands successfully validated and reused the existing
production installation and the independent lock-based installation.

Before-and-after comparisons confirmed that the following monitored
installation attributes were unchanged:

- Conda package inventory.
- Pip package inventory.
- Compiled POST installation target.
- Conda transaction history checksum.
- Compiled CAPE extension checksum.

The existing executable build body was byte-for-byte identical before
and after the centralized POST interface modification.

The complete P5D6 validation archive contains 57 checksum-verified
files, including installation evidence, numerical regression results,
dependency inventories and centralized build acceptance logs.

## Known scientific and technical limitations

### Cloud-top temperature

The reference runtime and the final WRF-Python-free configuration
produce a constant cloud-top temperature (CTT) of -459.6875 degrees F
in the tested first-hour summary products.

This value is nonphysical. Exact numerical agreement with the reference
does not establish scientific correctness for this field.

An intermediate configuration containing WRF-Python produced substantially
different CTT values. WRF-Python was removed to restore reference
reproducibility, not to establish the physical validity of CTT.

The implemented QC checks did not identify this nonphysical constant
field. CTT requires separate scientific investigation and improved QC
before operational use.

### Runtime warnings

The following warnings remain under investigation:

- MetPy: Failed to add gpm alias to meters.
- Dew-point calculation: divide by zero encountered in log.

The tested jobs completed successfully, but the scientific implications
of these warnings have not been fully established.

### Reproducibility scope

The explicit Conda lock reproduces package builds on Ursa Linux x86-64.
Pip dependencies are version-pinned and MontePython is commit-pinned,
but complete artifact-level cryptographic reproducibility has not
been established.

The existing production environment passes the required runtime checks
but is not an exact copy of the clean 273-package Conda inventory.

Uncached external package retrieval, WCOSS2 and NIMBUS portability,
complete end-to-end WoFS acceptance, swath processing, and the remaining
POST products are outside the current summary workflow validation scope.
