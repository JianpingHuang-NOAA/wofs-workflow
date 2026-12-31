# WoFS v1.0 POST Workflow Integration and Validation

## 1. Overview

The WoFS v1.0 POST workflow integrates ensemble SUMMARY,
continuous and discrete SWATH, and WEB postprocessing
into an NCO-style vertical workflow structure on Ursa.

The scientific processing is based on the pinned
cb-WoFS postprocessing implementation:

- Repository: frdd-wofs-post
- Current commit: set in Externals.cfg

The nine-cycle results in sections 1-11 were produced with
cbwofs-ursa-v1.0, commit 0f3321f5039b481103dc3c96220cd70ff011fb9c.

The workflow uses a dedicated, reproducible POST Python
environment managed by the WoFS workflow repository.

## 2. Workflow architecture

The operational shell launchers are:

- workflow/shell/post/jwofs_post_summary.sh
- workflow/shell/post/jwofs_post_swath.sh
- workflow/shell/post/jwofs_post_web.sh

The corresponding J-jobs are:

- jobs/JWOFS_POST_SUMMARY
- jobs/JWOFS_POST_SWATH
- jobs/JWOFS_POST_WEB

Developer submission and recovery controllers reside
under tests/ rather than the operational launcher directory.

The developer submission sequence is:

    Hourly SUMMARY array
            |
    Integrated SUMMARY publication
            |
          SWATH
            |
           WEB

Hourly SUMMARY tasks execute concurrently. Downstream
jobs use Slurm afterok dependencies.

SWATH and WEB processing verify upstream publication
receipts before generating their products.

## 3. Resource configuration used for validation

| Stage | CPUs/task | Memory | Time limit |
|---|---:|---:|---:|
| Hourly SUMMARY | 16 | 192G | 00:30:00 |
| Integrated SUMMARY | 1 | 24G | 01:00:00 |
| SWATH | 8 | 32G | 00:30:00 |
| WEB | 16 | 128G | 01:00:00 |

The SUMMARY publication memory allocation requires
additional review because one observed peak RSS
was approximately 24 GiB.

## 4. Production validation case

- Platform: NOAA Ursa
- Domain: CSP
- Initialization: 2026110215
- Forecast ensemble: 18 members
- Forecast output interval: 5 minutes
- Forecast durations: 3 and 6 hours
- Forecast cycles: 9
- Combined forecast duration: 42 hours

## 5. Final COM product inventory

| Cycle | ALL | SWT | 30M | 60M | WEB | Total |
|---|---:|---:|---:|---:|---:|---:|
| 1700 | 73 | 73 | 67 | 6 | 73 | 292 |
| 1730 | 37 | 37 | 31 | 3 | 37 | 145 |
| 1800 | 73 | 73 | 67 | 6 | 73 | 292 |
| 1830 | 37 | 37 | 31 | 3 | 37 | 145 |
| 1900 | 73 | 73 | 67 | 6 | 73 | 292 |
| 1930 | 37 | 37 | 31 | 3 | 37 | 145 |
| 2000 | 73 | 73 | 67 | 6 | 73 | 292 |
| 2030 | 37 | 37 | 31 | 3 | 37 | 145 |
| 2100 | 73 | 73 | 67 | 6 | 73 | 292 |
| Total | 513 | 513 | 459 | 42 | 513 | 2040 |

All nine cycles passed exact filename inventory,
nonempty-file checks, and publication receipt validation.

All 27 publication receipts passed validation,
including cross-stage receipt checksum relationships.

The final acceptance did not independently recompute
all NetCDF product checksums.

## 6. Final optimized workflow performance

The six-cycle production run was completed on
December 16, 2026.

All 48 task executions completed with exit code 0:0.

Runtimes below are in minutes and seconds.

| Cycle | Hours | Hourly max | SUMMARY publication | SWATH | WEB | Total |
|---|---:|---:|---:|---:|---:|---:|
| 1700 | 6 | 04:47 | 01:12 | 03:39 | 10:09 | 20:23 |
| 1800 | 6 | 05:01 | 01:09 | 03:44 | 10:09 | 20:08 |
| 1830 | 3 | 04:47 | 00:38 | 01:53 | 06:23 | 14:20 |
| 2000 | 6 | 04:43 | 01:04 | 03:27 | 10:19 | 19:55 |
| 2030 | 3 | 04:44 | 00:32 | 01:58 | 06:32 | 14:18 |
| 2100 | 6 | 04:48 | 01:05 | 03:26 | 10:24 | 19:57 |

Total runtime is measured from the first hourly task
start to WEB job completion, including inter-stage
scheduling delays but excluding initial queue wait.

Average end-to-end runtime:

- 6-hour forecast: approximately 20 minutes 6 seconds.
- 3-hour forecast: 14 minutes 19 seconds.

All six cycles generated 1458 products within
a combined wall-clock interval of 20 minutes 23 seconds.

## 7. WEB performance optimization

| Forecast duration | Earlier 4 CPUs | Final 16 CPUs | Speedup |
|---|---:|---:|---:|
| 6 hours | 31:56 | 10:15 | 3.12x |
| 3 hours | 17:09 | 06:28 | 2.66x |

The observed runtime reductions are approximately
68 percent and 62 percent, respectively.

These comparisons use different forecast cycles and
are not controlled same-input scaling experiments.

A direct performance comparison against the original
cb-WoFS workflow has not been completed.

## 8. Publication and DATA management

SENDCOM=YES enables publication to COM.

KEEPDATA=NO enables removal of temporary processing
products after successful publication.

Failed runs retain temporary data for investigation.

Publication receipts, runtime metadata, configuration
files and logs are retained.

Independent SWATH and WEB publication recovery
controllers are provided under tests/.

## 9. Scientific validation

Earlier SUMMARY validation demonstrated numerical
reproducibility against the selected reference outputs.

The continuous and discrete SWATH comparison covered
217 products and 2821 variable comparisons, with
exact agreement in those comparisons.

WEB validation covered product generation, inventory,
input provenance and publication integrity.

An independent full numerical comparison of WEB
products against legacy reference outputs remains
outstanding.

## 10. Known limitations

- Independent NCO scheduler integration must provide
  the required runtime initialization and metadata.
- The inherited cloud-top-temperature fallback is
  scientifically unphysical and requires future review.
- Cross-node publication locking has not been
  independently validated.
- Full automated forecast-to-POST scheduler integration
  remains to be validated.
- PNG generation was not part of this nine-cycle
  validation. See section 12.
- Direct performance comparison with the original
  cb-WoFS implementation remains outstanding.
- Historical source manifests retain their original
  paths and require the corresponding historical
  source version for recovery.

## 11. Acceptance conclusion

The CSP nine-cycle production validation passed:

- 9 forecast cycles.
- 2040 NetCDF products.
- 27 publication receipts.
- 48 successful task executions in the final
  six-cycle production run.

The validated workflow is ready for source-code review
and subsequent operational integration activities.


## 12. Extended PLOTTING integration and validation

The preceding nine-cycle validation results describe
the original integrated SUMMARY, SWATH and WEB workflow.

The subsequent PLOTTING implementation extends the
workflow to four POST components.

### Updated workflow architecture

    FORECAST
        |
      SUMMARY
        |
       SWATH
       /   \
     WEB  PLOTTING
       \   /
       FINAL

WEB and PLOTTING execute independently after successful
SWATH publication. PLOTTING does not require WEB products.

The FINAL_JOB dependency waits for both terminal jobs.

### Updated external dependency

The plotting validation used release cbwofs-ursa-v1.0.1:

    da5ed6b9e71a21d22389e4ff91dcd23d98968b21

The earlier nine-cycle results retain their original
validation provenance.

### Extended plotting acceptance

The R04C CSP experiment covers 21 forecast initialization
cycles from 202611021700 through 202611030300.

| Validation metric | Result |
|---|---:|
| Completed plotting jobs | 21/21 |
| Six-hour cycles | 11 |
| Three-hour cycles | 10 |
| Plotting families | 8/8 |
| Six-hour cycle PNGs | 15530 |
| Three-hour cycle PNGs | 7841 |
| Total cycle PNGs | 249240 |
| Shared domain PNGs | 14 |
| Total published PNGs | 249254 |
| Cycle acceptance checks | 21/21 PASS |

The plotting jobs used 12 CPUs, 128 GB memory,
batch QOS and a 60-minute walltime on Ursa.

### Native-driver equivalence and WEB independence

Native and NCO-style domain and timestep plotting
using identical R04C inputs produced 4460 of 4460
byte-identical PNGs.

The WEB independence experiment produced 7841 of 7841
byte-identical cycle PNGs and 7 of 7 byte-identical
domain PNGs.

### Consolidated regression results

| Regression category | Result |
|---|---:|
| SWATH publication | 14/14 PASS |
| Plotting inventory | 9/9 PASS |
| PNG integrity | 4/4 PASS |
| Plotting cleanup | 6/6 PASS |
| Unified submission | 10/10 PASS |
| Total enumerated tests | 43/43 PASS |

SUMMARY publication fixtures and POST installation
validation also passed.

### Acceptance scope

The extended plotting acceptance validates execution,
output completeness and publication for the tested
R04C configuration.

The unified submission tests validate dependency
construction, job tracking, duplicate protection
and submission failure handling using mock controllers
and mock Slurm submissions.

A new end-to-end Slurm execution of the complete
four-component controller has not been performed.

Historical cb-WoFS scientific equivalence and independent
NCO scheduler acceptance remain separate activities.

See [PLOTTING implementation and validation](post_plotting.md)
for detailed configuration, execution and validation results.
