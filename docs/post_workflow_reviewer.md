# WoFS v1.0 POST Workflow Reviewer Guide

## 1. Introduction and objectives

This pull request introduces the NCO-style implementation
of the WoFS v1.0 postprocessing workflow on NOAA Ursa.

The implementation consists of four major components:

- SUMMARY: ensemble summary processing.
- SWATH: continuous and discrete swath processing.
- WEB: interactive web-viewer NetCDF products.
- PLOTTING: native cb-WoFS graphical products.

The primary objective is to integrate the existing
cb-WoFS postprocessing capabilities into the NCO-style
WoFS workflow while preserving the native scientific
algorithms and static configurations.

The implementation introduces standardized job
structures, runtime configuration, workflow dependencies,
output validation, COM publication, completion receipts,
restart protection and temporary DATA management.

This guide provides a recommended review sequence,
implementation references, reproducible regression
testing instructions and a summary of the development
validation performed on Ursa.

## 2. Reference implementation

The external POST dependency is based on the native
cb-WoFS postprocessing implementation.

Reference repository:

https://github.com/MandaChasteen-NOAA/frdd-wofs-post

Pinned release:

    cbwofs-ursa-v1.0.1

Pinned commit:

    da5ed6b9e71a21d22389e4ff91dcd23d98968b21

The external dependency is specified in:

    Externals.cfg

The installed runtime records the source revision in:

    POST_PIN

The native POST implementation provides the scientific
processing algorithms, plotting algorithms and static
configuration files.

The WoFS workflow repository provides the integration,
execution, validation and publication infrastructure.

Reviewers should distinguish changes to workflow
integration from changes to the underlying scientific
algorithms.

## 3. Scope of this pull request

The PR includes:

- External POST dependency management.
- Dedicated POST Python environment.
- Native POST installation and runtime validation.
- NCO-style J-jobs and execution scripts.
- Slurm launchers for all four POST components.
- Shared runtime configuration.
- Developer submission and recovery controllers.
- Output completeness and integrity validation.
- Checksum-based COM publication.
- Completion receipts and restart protection.
- Safe temporary DATA cleanup.
- Regression tests and validation documentation.

Independent NCO scheduler integration and operational
acceptance are outside the completed validation scope
of this PR.

## 4. Workflow architecture

The integrated POST workflow follows the dependency
structure below:

    FORECAST
        |
        v
      SUMMARY
        |
        v
       SWATH
       /   \
      v     v
     WEB  PLOTTING
       \   /
        v v
       FINAL

SUMMARY requires completed forecast products.

SWATH requires validated and published SUMMARY products.

WEB and PLOTTING require validated SUMMARY and SWATH
products and can execute independently after SWATH.

PLOTTING does not require WEB products.

The unified developer submission controller returns
FINAL_JOB, which depends on successful completion of
both WEB and PLOTTING.

The final job is a dependency completion barrier.
Scientific and publication validation are performed
by the individual POST stages.

## 5. Recommended review sequence

Reviewers are encouraged to follow this sequence:

1. Review the external dependency and installation.
2. Review the shared runtime configuration.
3. Review the NCO-style job and execution structures.
4. Review SUMMARY processing and publication.
5. Review SWATH processing and publication.
6. Review WEB processing and publication.
7. Review PLOTTING processing and publication.
8. Review unified workflow dependencies.
9. Review output validation and DATA cleanup.
10. Execute the lightweight regression tests.

The detailed component documentation provides
additional implementation and validation information.

## 6. Source-code navigation

### 6.1 External dependency and installation

| File | Purpose |
|---|---|
| Externals.cfg | External POST source revision |
| sorc/build.sh | Integrated workflow build interface |
| sorc/build_post_ursa.sh | Native POST installation |
| sorc/install_post_python.sh | Dedicated Python environment |
| ush/activate_post_python.sh | Runtime environment activation |
| tests/check_post_python.py | Python dependency validation |
| tests/check_post_cape.sh | CAPE installation preflight |

Review priorities:

- Reproducibility of the pinned installation.
- Isolation of the POST Python environment.
- Consistency between source and installed revisions.
- Compatibility with the Ursa execution environment.
- Preservation of existing non-POST build functionality.

### 6.2 Shared runtime configuration

| File | Purpose |
|---|---|
| parm/post/run_config.yaml | Shared runtime configuration template |
| parm/post/plotting_inventory_wrf3km_18mem.json | Validated plotting inventory |

The shared run_config.yaml is a template.

Each POST execution prepares its own runtime
configuration without modifying the shared template.

Native static configuration files under wofs/conf
are not intended to be modified at runtime.

The validated baseline configuration includes:

- WRF grid.
- 3-km horizontal grid spacing.
- 18 ensemble members.
- Five-minute forecast output intervals.
- Six-hour forecasts for hourly initialization cycles.
- Three-hour forecasts for half-hour initialization cycles.

Review priorities:

- Separation of runtime and static configurations.
- Correct UTC date and initialization time handling.
- Consistency of ensemble size and forecast duration.
- Avoidance of unintended runtime configuration changes.

### 6.3 SUMMARY

| File | Purpose |
|---|---|
| workflow/shell/post/jwofs_post_summary.sh | Slurm launcher |
| jobs/JWOFS_POST_SUMMARY | NCO-style job |
| scripts/exwofs_post_summary.sh | SUMMARY execution |
| tests/submit_post_summary.sh | Submission controller |
| tests/check_summary_publication.py | Publication regression tests |

SUMMARY generates ensemble summary products from
completed forecast files.

Review priorities:

- Forecast input completeness.
- Hourly processing and integrated publication.
- Correct three-hour and six-hour inventories.
- Numerical and metadata validation.
- Publication receipt generation.

Detailed documentation:

- [SUMMARY implementation](post_summary.md)
- [SUMMARY validation](post_summary_validation.md)

### 6.4 SWATH

| File | Purpose |
|---|---|
| workflow/shell/post/jwofs_post_swath.sh | Slurm launcher |
| jobs/JWOFS_POST_SWATH | NCO-style job |
| scripts/exwofs_post_swath.sh | SWATH execution |
| ush/post_swath.py | Input and output validation |
| tests/submit_post_swath.sh | Submission controller |
| tests/submit_post_swath_publish.sh | Publication recovery |
| tests/check_swath_publication.py | Publication regression tests |

SWATH generates continuous SWT products and discrete
30-minute and 60-minute swath products.

Review priorities:

- SUMMARY receipt and checksum validation.
- Swath product inventory and forecast lead times.
- Publication restart behavior.
- Protection against conflicting destination files.
- Handling of interrupted publication.

Detailed documentation:

- [SWATH implementation](post_swath.md)

### 6.5 WEB

| File | Purpose |
|---|---|
| workflow/shell/post/jwofs_post_web.sh | Slurm launcher |
| jobs/JWOFS_POST_WEB | NCO-style job |
| scripts/exwofs_post_web.sh | WEB execution |
| ush/post_web.py | Input preparation and validation |
| tests/submit_post_web.sh | Submission controller |
| tests/submit_post_web_publish.sh | Publication recovery |

WEB generates NetCDF products for interactive
web visualization.

Review priorities:

- Validation of SUMMARY and SWATH dependencies.
- Correct runtime configuration.
- Expected WEB product inventory.
- Publication completeness and restart protection.

Detailed documentation:

- [WEB implementation](post_web.md)

### 6.6 PLOTTING

| File | Purpose |
|---|---|
| workflow/shell/post/jwofs_plotting.sh | Slurm launcher |
| jobs/JWOFS_PLOTTING | NCO-style job |
| scripts/exwofs_plotting.sh | Native plotting execution |
| ush/post_plotting.py | Input preparation and PNG validation |
| ush/plotting_expected_inventory.py | Exact output inventory validation |
| ush/publish_post_plotting.py | Checksum-based publication |
| tests/submit_post_plotting.sh | Submission controller |
| tests/check_post_plotting.py | Plotting regression tests |

The implementation enables all eight native plotting
families by default:

- domain
- timestep
- member
- paintball
- swath
- severe
- hourly
- qpf

The expected full-family output inventory is specific
to the validated WRF 3-km, 18-member configuration.

| Forecast duration | Cycle PNGs | Shared domain PNGs |
|---|---:|---:|
| Six hours | 15530 | 7 |
| Three hours | 7841 | 7 |

Review priorities:

- Preservation of the native plotting driver.
- Correct staging of SUMMARY and SWATH products.
- Independence from WEB products.
- Exact filename and forecast lead-time validation.
- PNG integrity and checksum verification.
- Shared domain map publication.
- Concurrent publication protection.
- Idempotent publication and safe cleanup.

Detailed documentation:

- [PLOTTING implementation](post_plotting.md)

### 6.7 Unified submission and cleanup

| File | Purpose |
|---|---|
| tests/submit_post.sh | Unified POST submission controller |
| tests/check_post_submission.py | Dependency regression tests |
| tests/readme_wofs_post_submission | Submission instructions |
| ush/cleanup_post_data.sh | Safe temporary DATA cleanup |

Review priorities:

- Correct SUMMARY-to-SWATH dependencies.
- Independent WEB and PLOTTING execution.
- FINAL_JOB dependency construction.
- Duplicate-submission protection.
- Submission failure handling.
- Preservation of published COM products.
- SENDCOM and KEEPDATA behavior.

## 7. COM publication and DATA management

The regional POST COM directory contains the published
NetCDF and graphical products.

NetCDF products:

    POST_COM_DIR/YYYYMMDD/summary_files/HHMM/

Cycle-specific plotting products:

    POST_COM_DIR/YYYYMMDD/image_files/HHMM/

Shared domain maps:

    POST_COM_DIR/YYYYMMDD/image_files/

The individual POST stages validate their inputs and
outputs and generate publication completion receipts.

Publication is designed to prevent silent replacement
of conflicting products.

For PLOTTING, the publication implementation includes
checksum verification, staged installation and a
date-level publication lock.

Temporary DATA cleanup is controlled by SENDCOM
and KEEPDATA.

| SENDCOM | KEEPDATA | Expected behavior |
|---|---|---|
| NO | YES | Retain unpublished products |
| NO | NO | Retain unpublished products |
| YES | YES | Publish and retain temporary products |
| YES | NO | Publish and clean temporary products after success |

Reviewers should verify that cleanup cannot remove
published COM products or unrelated working directories.

## 8. Reproducible reviewer testing

### 8.1 Prerequisites

The following commands assume:

- An authorized Ursa account.
- A checkout of the POST feature branch.
- Access to the pinned external POST dependency.
- An installed dedicated POST Python environment.

Use the installation instructions in the repository
README and component documentation if the POST
environment has not yet been installed.

Set HOMEwofs to the reviewer checkout, not another
developer's working directory.

### 8.2 Runtime environment

    cd /path/to/wofs-workflow

    export HOMEwofs="$PWD"
    export POST_ENV="$HOMEwofs/python_env_post"
    export WOFS_PYTHON="$POST_ENV/bin/python"

    export POST_INSTALL="$(realpath -e \
        "$HOMEwofs/sorc/.post-install/current")"

    export PYTHONPATH="$HOMEwofs/ush:$POST_INSTALL"
    export PYTHONNOUSERSITE=1

    test -x "$WOFS_PYTHON"
    test -d "$POST_INSTALL"

### 8.3 POST installation validation

    bash sorc/build.sh --post-check

Expected completion marker:

    POST_INSTALLATION_PASS

The installation validation checks the dedicated
Python environment, native modules and CAPE preflight.

### 8.4 SUMMARY publication regression

    "$WOFS_PYTHON" tests/check_summary_publication.py

Expected completion marker:

    SUMMARY_FIXTURE_PASS

The fixtures exercise three-hour and six-hour
SUMMARY publication.

### 8.5 SWATH publication regression

    "$WOFS_PYTHON" tests/check_swath_publication.py

Expected results:

    PUBLICATION_TESTS_PASSED: 14
    PUBLICATION_TESTS_FAILED: 0

The tests exercise normal publication, repeated
publication, corrupted inputs, conflicting destinations,
invalid receipts, interrupted installation and recovery.

### 8.6 PLOTTING regression

    "$WOFS_PYTHON" tests/check_post_plotting.py

Expected results:

    Ran 19 tests
    OK

The tests include:

- Nine exact inventory tests.
- Four PNG integrity tests.
- Six cleanup safety tests.

### 8.7 Unified submission regression

    "$WOFS_PYTHON" tests/check_post_submission.py

Expected results:

    Ran 10 tests
    OK

The tests use mock stage controllers and mock Slurm
submissions to validate dependency construction,
job tracking, prerequisite checks, duplicate protection
and submission failure handling.

### 8.8 Shell syntax validation

    for FILE in \
        workflow/shell/post/*.sh \
        jobs/JWOFS_POST_* \
        jobs/JWOFS_PLOTTING \
        scripts/exwofs_post_*.sh \
        scripts/exwofs_plotting.sh \
        tests/submit_post*.sh \
        ush/cleanup_post_data.sh
    do
        bash -n "$FILE" || exit 1
        echo "[PASS] $FILE"
    done

### 8.9 Expected regression summary

| Regression category | Expected result |
|---|---:|
| SWATH publication | 14/14 PASS |
| Plotting inventory | 9/9 PASS |
| PNG integrity | 4/4 PASS |
| Plotting cleanup | 6/6 PASS |
| Unified submission | 10/10 PASS |
| Total enumerated tests | 43/43 PASS |

SUMMARY publication fixtures, POST installation
validation and shell syntax checks should also pass.

These lightweight tests do not require a new
forecast simulation or full plotting execution.

## 9. Development validation on Ursa

### 9.1 SUMMARY, SWATH and WEB

The earlier integrated three-component workflow
completed nine CSP forecast initialization cycles.

Results:

- 2040 NetCDF products.
- 27 verified publication receipts.
- Successful three-hour and six-hour processing.
- Successful integrated COM publication.

These results retain their original validation
provenance and should not be interpreted as a
new four-component integrated acceptance test.

### 9.2 Native PLOTTING equivalence

For the R04C CSP experiment initialized at
202611021700, native and NCO-style domain and
timestep plotting used identical input products.

Results:

- 4453 cycle PNGs.
- Seven domain PNGs.
- 4460 of 4460 byte-identical PNGs.

This establishes plotting workflow reproducibility
for the tested identical-input configuration.

### 9.3 WEB independence

The three-hour full-family plotting experiment
was repeated without WEB input products.

Results:

- 7841 of 7841 byte-identical cycle PNGs.
- Seven of seven byte-identical domain PNGs.
- All expected plotting products generated.

This validates the removal of WEB as a plotting
dependency for the tested configuration.

### 9.4 Extended plotting acceptance

Case:

    R04C CSP
    WoFS initialization: 2026110215

Forecast initialization cycles:

    202611021700 through 202611030300

| Metric | Result |
|---|---:|
| Completed plotting jobs | 21/21 |
| Six-hour cycles | 11 |
| Three-hour cycles | 10 |
| Plotting families | 8/8 |
| Cycle PNGs | 249240 |
| Shared domain PNGs | 14 |
| Total published PNGs | 249254 |
| Cycle acceptance checks | 21/21 PASS |

The validated plotting resource configuration was:

- Ursa u1-compute partition.
- Batch QOS.
- 12 CPUs.
- 128 GB memory.
- 60-minute walltime.

### 9.5 Integration with develop

The POST implementation was committed as:

    366ec5b

The feature branch was subsequently integrated with
develop commit:

    4a598ab

This develop revision includes the merged FORECAST
implementation from PR #10.

The integration merge commit was:

    e10797b

The merge completed without conflicts.

All 43 enumerated POST regression tests, SUMMARY
publication fixtures, installation validation and
shell syntax checks passed after the merge.

The existing POST environment and native installation
were reused successfully during post-merge validation.

## 10. Recommended reviewer checklist

### NCO-style workflow structure

- [ ] J-jobs and execution scripts have clear responsibilities.
- [ ] Required environment variables are validated.
- [ ] Runtime DATA and COM directories are managed consistently.
- [ ] Failure conditions produce appropriate nonzero exit codes.
- [ ] Slurm resource settings are appropriate for Ursa.

### Scientific consistency

- [ ] Native POST scientific algorithms are preserved.
- [ ] Native static configurations are not modified at runtime.
- [ ] Ensemble size and forecast duration are consistent.
- [ ] Expected products and forecast lead times are correct.
- [ ] Validation claims are supported by the documented tests.

### Workflow integration

- [ ] SUMMARY depends on completed forecast products.
- [ ] SWATH depends on successful SUMMARY publication.
- [ ] WEB and PLOTTING depend on SWATH.
- [ ] PLOTTING does not depend on WEB.
- [ ] FINAL_JOB waits for both terminal jobs.
- [ ] Duplicate submissions and failures are handled safely.

### Publication and recovery

- [ ] Input and output inventories are validated.
- [ ] Publication receipts record sufficient provenance.
- [ ] Checksum validation protects product integrity.
- [ ] Conflicting products are not silently overwritten.
- [ ] Supported publication recovery behavior is documented.
- [ ] Cleanup preserves published COM products.

### Maintainability and reproducibility

- [ ] External dependency revisions are pinned.
- [ ] Shared configuration is used consistently.
- [ ] Python environment requirements are reproducible.
- [ ] Regression tests are understandable and repeatable.
- [ ] Component documentation matches implementation.
- [ ] Known limitations are clearly documented.

## 11. Known limitations and subsequent activities

The following activities remain outside the completed
acceptance scope of this PR:

1. Full end-to-end Slurm acceptance of the unified
   four-component submission controller.

2. Independent NCO scheduler integration and
   operational acceptance.

3. Scientific comparison against historical cb-WoFS
   products using independently generated forecast
   and data assimilation inputs.

4. Revalidation of exact plotting inventories for
   alternative ensemble sizes, grid configurations
   or modified native plotting configurations.

The unified controller regression tests use mocked
submissions. They do not establish actual integrated
Slurm execution of all four POST components.

The native plotting equivalence tests use identical
R04C input products. They do not establish complete
scientific equivalence with historical cb-WoFS.

The installation validation emits a nonfatal MetPy
warning concerning the gpm alias. Installation and
regression checks completed successfully despite
this warning.

The permanent plotting regression tests cover
inventory validation, PNG integrity and cleanup.
Full publication behavior was additionally exercised
through the Ursa plotting validation experiments.

## 12. Supporting documentation

Reviewers may refer to:

- [SUMMARY implementation](post_summary.md)
- [SUMMARY scientific validation](post_summary_validation.md)
- [SWATH implementation](post_swath.md)
- [WEB implementation](post_web.md)
- [PLOTTING implementation](post_plotting.md)
- [Integrated POST validation](post_workflow_validation.md)
- [POST submission instructions](../tests/readme_wofs_post_submission)

## 13. Review requested

Reviewers are encouraged to focus on the correctness,
reliability and maintainability of the NCO-style
POST workflow implementation.

Particular attention is requested for:

- NCO-style job and execution interfaces.
- Consistency with the reference cb-WoFS implementation.
- Runtime configuration and dependency management.
- Output completeness and publication integrity.
- Restart protection and temporary DATA cleanup.
- Reproducibility of the regression tests.
- Accuracy of the documented validation scope.

Reviewer feedback will be incorporated before
integration into the develop branch.
