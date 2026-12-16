# WoFS v1.0 Swath Postprocessing

## Overview

The NCO-style WoFS swath workflow generates continuous
and discrete swath products from validated ensemble
summary (ALL) NetCDF files.

The implementation uses the pinned frdd-wofs-post
external and the workflow-owned POST Python environment.

No WRF forecast files are required for swath processing.

## Products

- SWT: continuous swath at five-minute intervals.
- 30M: rolling 30-minute discrete swath.
- 60M: hourly 60-minute discrete swath.

For three-hour forecasts, the workflow generates
37 SWT, 31 30M and 3 60M products.

For six-hour forecasts, the workflow generates
73 SWT, 67 30M and 6 60M products.

The upstream scientific algorithms are preserved.

## Workflow structure

- jobs/JWOFS_POST_SWATH
- scripts/exwofs_post_swath.sh
- ush/post_swath.py
- workflow/shell/post/jwofs_post_swath.sh
- tests/submit_post_swath.sh
- tests/submit_post_swath_publish.sh

## Execution on Ursa

Configure HOMEwofs, POST_WORK and POST_COM_DIR.

POST_COM_DIR must contain validated ensemble summary files
and summary_complete.json before SWATH processing begins.

Submit integrated processing and publication:

    SENDCOM=YES KEEPDATA=NO \
        bash tests/submit_post_swath.sh 202611021930

SENDCOM=YES is the default. Publication runs within the
same SWATH job after successful scientific processing.

For scratch-only processing:

    SENDCOM=NO KEEPDATA=YES \
        bash tests/submit_post_swath.sh 202611021930

For publication recovery from a compatible completed
scientific run with retained products:

    bash tests/submit_post_swath_publish.sh \
        202611021930 /absolute/path/to/swath/run

The unified developer controller manages dependencies
between SUMMARY, SWATH and WEB.

## Resource configuration

Default integrated SWATH resources:

- 8 CPUs
- 32 GiB memory
- 30-minute wall time

Standalone publication recovery defaults:

- 1 CPU
- 16 GiB memory
- 30-minute wall time

## Publication and restart

The workflow verifies input summary receipts,
source manifests, product inventories and SHA256 checksums.

Publication uses an exclusive advisory lock, staged
file installation and non-overwrite protection.

Previously installed matching products can be reused.
Conflicting files are rejected.

The swath_complete.json receipt is installed only
after all expected swath products pass verification.

Downstream consumers must require this completion receipt.

## Validation

Development validation was conducted on Ursa using
the CSP domain for the 2026110215 case.

Three-hour and six-hour upstream reference experiments:

- 217 swath products.
- 2821 independent numerical variable comparisons.
- All comparisons passed with zero numerical differences.

NCO scientific processing experiments:

- Three-hour cycle 202611021930.
- Six-hour cycle 202611021900.
- All expected products generated successfully.

Forecast dependency removal regression:

- 71 bit-for-bit identical products.
- 923 identical numerical variable comparisons.

Synthetic publication acceptance:

- 14 tests passed.
- Zero failures.
- Normal publication, duplicate publication, conflicts,
  checksum rejection, locking and interrupted restart.

Integrated three-hour isolated COM experiment:

- 37 independently copied ALL inputs.
- 71 published swath products.
- 216 independent NetCDF checksum verifications.
- 71 bit-for-bit identical reference/published files.
- 923 identical numerical variable comparisons.
- Zero maximum absolute numerical errors.
- Original production ALL files and receipt preserved.

Slurm execution times:

- Scientific processing: 93 seconds.
- Publication: 67 seconds.
- Independent integrity verification: 42 seconds.
- Numerical regression: 48 seconds.

## Known limitations

This is development acceptance, not operational acceptance.

Cross-node publication locking, actual process termination
recovery and production ACL inheritance remain to be validated.

Integrated three-hour and six-hour publication passed the
nine-cycle CSP production acceptance.

Standalone publication restart has passed synthetic
publication testing but not real-data controller testing.

Publication verifies original ALL files and receipts,
but does not independently revalidate every scratch ALL
symbolic link at publication time.

Source manifests detect changes before execution but do
not make workflow source files immutable during execution.

Historical runs with older source manifests are not
automatically compatible with the standalone controller.

The upstream rainfall accumulation and reflectivity
handling semantics are preserved. Numerical agreement
does not independently establish physical correctness.

The ensemble summary CTT fallback limitation remains
documented in the summary validation documentation.

Integrated SUMMARY, SWATH and WEB processing passed
the nine-cycle CSP production acceptance.

Operational portability and full scheduler integration
remain outstanding.

See [integrated workflow validation](post_workflow_validation.md)
for final inventory and runtime results.
