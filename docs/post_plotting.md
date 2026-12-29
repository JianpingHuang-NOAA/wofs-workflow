# WoFS v1.0 PLOTTING Implementation

## 1. Purpose

The PLOTTING component integrates the native cb-WoFS
plotting driver into the NCO-style WoFS v1.0 workflow
on NOAA Ursa.

The implementation preserves the upstream plotting
algorithms and static configuration while providing
workflow-controlled runtime configuration, Slurm
execution, output validation, publication and cleanup.

## 2. External POST dependency

The POST source is pinned to:

- Release: cbwofs-ursa-v1.0.1
- Commit: da5ed6b9e71a21d22389e4ff91dcd23d98968b21

The source revision is recorded in Externals.cfg.
The installed runtime records its revision in POST_PIN.

The dedicated POST Python environment is shared by
SUMMARY, SWATH, WEB and PLOTTING.

## 3. Implementation components

| Component | File |
|---|---|
| Slurm launcher | workflow/shell/post/jwofs_plotting.sh |
| NCO-style job | jobs/JWOFS_PLOTTING |
| Execution script | scripts/exwofs_plotting.sh |
| Input preparation and validation | ush/post_plotting.py |
| Expected inventory | ush/plotting_expected_inventory.py |
| Publication | ush/publish_post_plotting.py |
| Cleanup | ush/cleanup_post_data.sh |
| Submission controller | tests/submit_post_plotting.sh |
| Regression tests | tests/check_post_plotting.py |
| Unified controller | tests/submit_post.sh |
| Unified controller tests | tests/check_post_submission.py |

## 4. Runtime configuration

PLOTTING uses the shared runtime configuration template:

    parm/post/run_config.yaml

Each plotting run creates its own DATA/run_config.yaml.
The shared template is not modified at runtime.

Native static plotting configuration files under
wofs/conf are not modified at runtime.

The validated baseline uses:

- WRF grid
- 3-km grid spacing
- 18 ensemble members
- 5-minute forecast output interval
- 6-hour forecasts for hourly initialization cycles
- 3-hour forecasts for half-hour initialization cycles

All eight plotting families are enabled by default:

    domain,timestep,member,paintball,swath,severe,hourly,qpf

The native driver is invoked through:

    python -m wofs.scripts.run_post

with the plots step selected.

## 5. Workflow dependencies

The unified POST workflow implements:

    FORECAST
        |
      SUMMARY
        |
       SWATH
       /   \
     WEB  PLOTTING
       \   /
       FINAL

PLOTTING requires published SUMMARY and SWATH products.
WEB products are not required.

WEB and PLOTTING can execute independently after
successful SWATH publication.

The unified controller returns a numeric FINAL_JOB
that depends on successful completion of both WEB
and PLOTTING.

## 6. Standalone submission

Required environment variables:

- HOMEwofs: workflow repository
- POST_WORK: temporary POST working directory
- POST_COM_DIR: regional COM POST directory
- PLOT_GEO: WPS GEOGRID geo_em.d01.nc

POST_COM_DIR must point to the POST directory itself,
not its parent regional COM directory.

Example:

    export POST_COM_DIR=/path/to/regional/COM/POST
    export PLOT_GEO=/path/to/regional/COM/WPS/GEOGRID/geo_em.d01.nc
    export SENDCOM=YES
    export KEEPDATA=NO

    bash tests/submit_post_plotting.sh YYYYMMDDHHMM

The submission controller reports PLOTTING_JOB and
records the run directory and job ID.

The validated Ursa plotting resource configuration is:

- Partition: u1-compute
- QOS: batch
- CPUs: 12
- Memory: 128 GB
- Walltime: 60 minutes

## 7. Unified POST submission

The unified controller additionally requires
FCST_COM_DIR and the forecast completion receipt.

    SENDCOM=YES KEEPDATA=NO \
        bash tests/submit_post.sh YYYYMMDDHHMM

The controller records SUMMARY, SWATH, WEB,
PLOTTING and FINAL job IDs in jobs.tsv.

Duplicate submissions are rejected.

## 8. Input validation

PLOTTING validates the published SUMMARY and SWATH
completion receipts and expected input inventories.

Input checksums and source provenance are recorded
in the plotting input manifest.

The required input products are ALL, SWT, 30M and 60M.
WEB products are not required.

When an upstream dependency is provided, input
receipt checks are deferred until batch execution.

## 9. Output validation

The validated full-family inventory is maintained in:

    parm/post/plotting_inventory_wrf3km_18mem.json

Expected output counts are:

| Forecast duration | Cycle PNGs | Shared domain PNGs |
|---|---:|---:|
| 6 hours | 15530 | 7 |
| 3 hours | 7841 | 7 |

Validation includes exact expected filenames and
forecast lead times, rather than file counts alone.

PNG integrity, dimensions, file sizes and checksums
are recorded in the output inventory.

Full-family validation also checks the supported runtime
configuration.

The exact inventory is specific to the validated
WRF 3-km, 18-member configuration. Changes to the
native plotting configuration that add, remove or
rename plots require updating the inventory.

## 10. Publication and cleanup

Published plotting products are located under:

    POST_COM_DIR/YYYYMMDD/image_files/HHMM/

Shared domain maps are published under:

    POST_COM_DIR/YYYYMMDD/image_files/

Publication uses checksum verification, a date-level
publication lock and staged installation.

Successful publication creates:

    plotting_complete.json

Repeated publication of identical validated products
is supported. Conflicting products are rejected.

When SENDCOM=YES and KEEPDATA=NO, temporary plotting
products under DATA/POST are removed after successful
publication.

Runtime configuration, input and output inventories,
completion metadata and Slurm logs are preserved.

Unpublished products are retained when SENDCOM=NO.

## 11. Validation on Ursa

### Native-driver equivalence

For the R04C CSP experiment initialized at
202611021700, the domain and timestep plotting
comparison produced:

- 4453 cycle PNGs
- 7 domain PNGs
- 4460 of 4460 byte-identical PNGs

This comparison used identical R04C input products
for native and NCO-style plotting.

### Full-family plotting

All eight plotting families were successfully
executed and validated for both 6-hour and 3-hour
forecast cycles.

### WEB independence

The 3-hour plotting experiment was repeated using
SUMMARY and SWATH inputs without WEB products.

The comparison produced:

- 7841 of 7841 byte-identical cycle PNGs
- 7 of 7 byte-identical domain PNGs

### Extended 21-cycle validation

Case: R04C CSP, 20261102 15 UTC initialization.

Forecast initialization cycles:

    202611021700 through 202611030300

Results:

- 21 of 21 plotting jobs completed successfully.
- 11 six-hour forecast cycles.
- 10 three-hour forecast cycles.
- 249240 cycle PNGs.
- 14 shared domain PNGs across two dates.
- 249254 total published PNGs.
- All 21 cycle acceptance checks passed.

## 12. Regression testing

Run with the dedicated POST Python environment:

    python tests/check_post_plotting.py
    python tests/check_post_submission.py

Plotting regression results:

- Exact inventory tests: 9 passed.
- PNG integrity tests: 4 passed.
- Cleanup safety tests: 6 passed.
- Total: 19 passed, 0 failed.

Unified submission regression results:

- 10 passed, 0 failed.

Existing POST regression results:

- SUMMARY publication fixtures: PASS.
- SWATH publication: 14 passed, 0 failed.
- POST installation validation: PASS.

Combined enumerated regression tests:

    43 passed, 0 failed.

## 13. Validation scope and limitations

The unified submission regression tests use mocked
stage controllers and Slurm submissions.

They validate dependency construction, job tracking,
duplicate-submission protection, prerequisite checks
and submission failure handling.

They do not constitute a new end-to-end execution of
the integrated four-component controller on Slurm.

The permanent plotting tests cover inventory
validation, PNG integrity and cleanup safety.
Full plotting publication has been validated through
the Ursa plotting experiments.

Native-driver equivalence with identical R04C inputs
does not establish scientific equivalence with the
historical cb-WoFS experiment.

The scientific comparison against historical cb-WoFS
products is a separate evaluation activity.
