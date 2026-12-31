# WoFS v1.0 WEB Postprocessing

## Overview

The NCO-style WEB workflow generates NetCDF data for
the WoFS interactive web viewer using the pinned
frdd-wofs-post external and workflow-owned POST
Python environment.

WEB processing does not generate PNG figures.

## Input dependencies

WEB processing requires validated ALL, SWT, 30M
and 60M products, together with summary_complete.json
and swath_complete.json.

Direct WRF forecast files are not required.

## Workflow components

- jobs/JWOFS_POST_WEB
- scripts/exwofs_post_web.sh
- ush/post_web.py
- ush/publish_post_web.py
- workflow/shell/post/jwofs_post_web.sh
- tests/submit_post_web.sh
- tests/submit_post_web_publish.sh

## Execution

Configure HOMEwofs, POST_WORK and POST_COM_DIR.

Submit integrated WEB processing and publication:

    SENDCOM=YES KEEPDATA=NO \
        bash tests/submit_post_web.sh 202611021930

Default resources:

- 16 CPUs
- 128 GiB memory
- 60-minute wall time

Override these resources using POST_WEB_CPUS,
POST_WEB_MEM and POST_WEB_TIME.

SENDCOM=YES enables publication within the WEB job.
KEEPDATA=NO removes temporary products after successful
publication.

For publication recovery from a compatible completed
scientific run with retained products:

    bash tests/submit_post_web_publish.sh \
        202611021930 /absolute/path/to/web/run

Standalone recovery defaults to one CPU, 16 GiB memory
and a 30-minute wall time.

## Publication

The publication utility verifies input receipts,
input checksums and WEB product checksums.

Existing destination files are never overwritten.
Matching files can be reused.

The web_complete.json receipt is created only after
all expected WEB files have passed verification.

Consumers should use this receipt to identify
completed WEB publication.

## Development validation on Ursa

Case: CSP, 202611021930
Forecast duration: 3 hours
Ensemble size: 18
Horizontal grid: 300 x 300

WEB processing job 29192160:

- 37 of 37 WEB files generated.
- Zero failed tasks.
- Runtime: 16 minutes 29 seconds.
- Total WEB file size: 577647090 bytes.

Sampled WEB variable inventories:

- Lead 0 minutes: 184 variables.
- Lead 25 minutes: 184 variables.
- Lead 30 minutes: 189 variables.
- Lead 60 minutes: 237 variables.
- Lead 120 minutes: 237 variables.
- Lead 180 minutes: 246 variables.

WEB publication job 29210459:

- 37 WEB files installed.
- Runtime: 24 seconds.
- Input and output checksum verification passed.
- Publication completion receipt created.

Final isolated COM inventory:

- ALL: 37
- SWT: 37
- 30M: 31
- 60M: 3
- WEB: 37
- Total: 145 NetCDF files.

## Final integrated validation

All nine CSP cycles passed WEB processing and publication
acceptance, producing 513 WEB files.

With 16 CPUs, average integrated WEB runtimes were:

- Three-hour forecasts: 6 minutes 28 seconds.
- Six-hour forecasts: 10 minutes 15 seconds.

Real-data WEB publication recovery passed for cycle
202611021730 without recomputing scientific products.

See [integrated workflow validation](post_workflow_validation.md)
for the complete production results.

## Known limitations


- Independent numerical comparisons against legacy
  CB-WoFS WEB products have not been performed.
- Cross-node publication locking remains unvalidated.
- Historical recovery requires matching source manifests.
- A controlled same-input resource scaling experiment
  has not been performed.
- Operational scheduler integration remains outstanding.
- PNG plotting is a separate step. See
  [PLOTTING implementation](post_plotting.md).
- Existing upstream scientific limitations remain
  applicable to derived WEB products.
