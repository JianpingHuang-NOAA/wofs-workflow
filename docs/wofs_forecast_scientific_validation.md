# WoFS v1.0 Forecast Workflow Scientific Validation

## 1. Objectives

The scientific validation of the NCO-compliant WRF-based
Warn-on-Forecast System (WoFS) v1.0 forecast workflow
was conducted to:

- Establish numerical reproducibility of the converted
  WRF forecast executable under controlled inputs.
- Validate three-hour and six-hour forecast configurations.
- Investigate differences between the historical and
  converted forecast workflows.
- Evaluate the scientific impact of expanding the forecast
  ensemble from 18 to 36 members.
- Assess agreement in severe-weather ensemble probability
  guidance.

## 2. Validation configuration

| Parameter | Configuration |
|---|---|
| Computing platform | NOAA Ursa |
| Domain | CSP |
| Case date | November 2, 2026 |
| Six-hour initialization | 1700 UTC |
| Six-hour forecast end | 2300 UTC |
| Horizontal grid spacing | 3 km |
| Historical forecast members | 18 |
| Converted forecast members | 36 |
| Boundary-condition members | 18 |
| Auxiliary output interval | 5 minutes |
| Six-hour WRF MPI tasks per member | 128 |
| Three-hour WRF MPI tasks per member | 72 |

The six-hour scientific evaluation used hourly snapshots
from forecast hours 0 through 6.

The three-hour controlled executable experiment used
a development initialization at 1530 UTC. Operational
half-hour initialization validation is addressed separately.

## 3. Controlled executable reproducibility

The historical and converted WRF executables were
evaluated using identical initial conditions, boundary
conditions, namelist configurations, and runtime inputs
for representative ensemble members 1, 19, and 36.

| Experiment | Compared files | Byte-identical files |
|---|---:|---:|
| Three-hour forecast | 117 | 117 |
| Six-hour forecast | 225 | 225 |
| Total | 342 | 342 |

All 342 controlled forecast output comparisons were
byte-identical.

These results establish executable reproducibility
under the tested runtime configurations. They do not
imply that historical end-to-end forecasts with different
initial and boundary conditions must be identical.

## 4. Full ensemble forecast execution

The converted six-hour forecast workflow successfully
completed all 36 ensemble members for the CSP case
initialized at 1700 UTC.

Each member produced:

- 73 auxiliary forecast output files.
- Two WRF history output files.

The complete ensemble produced 2,700 forecast files.

The forecast workflow uses 36 initial-condition members
and 18 boundary-condition members. Boundary-condition
members are assigned cyclically to forecast members.

## 5. Historical boundary-condition update investigation

An investigation of historical forecast runtime inputs
and execution logs identified a boundary-condition update
failure affecting all 18 historical forecast members
in the tested six-hour forecast case.

The historical forecast job attempted to execute:

    /update_wrf_bc

The executable was not available at this path.

Controlled boundary-update experiments demonstrated
bit-for-bit agreement between the historical and
converted boundary-update executables when provided
with identical inputs.

The converted workflow successfully performs the
boundary-condition update.

The corrected procedure is retained in the converted
workflow rather than reproducing the historical failure.

## 6. Historical forecast reproduction

A controlled factorial experiment was conducted using
historical and converted initial conditions together
with original and updated boundary conditions.

The experiment demonstrated that both analysis-input
differences and boundary-condition updates contribute
to the historical forecast differences.

The interaction between these factors becomes important
for several convective variables as forecast lead time
increases.

Using the historical initial conditions and original
boundary conditions, the historical member 1 forecast
was reproduced exactly at the stored variable-data level.

All 6,584 corresponding NetCDF variable arrays were
identical across 75 forecast output files.

Four complete files were byte-identical. The remaining
71 files exhibited detected differences in XTIME metadata,
rather than stored variable values.

## 7. Common-member forecast evaluation

The 18 common forecast members were evaluated at seven
hourly forecast lead times.

A total of 126 corresponding hourly forecast file pairs
were compared.

The evaluation included atmospheric state variables,
near-surface fields, convective diagnostics, hail,
reflectivity, and precipitation.

The historical and converted forecasts are not expected
to be bit-for-bit identical when their analysis and
boundary-condition inputs differ.

## 8. Ensemble mean and spread

The ensemble statistical evaluation included 20 variables,
seven forecast lead times, three ensemble comparisons,
and two statistical fields: ensemble mean and spread.

A total of 840 statistical comparisons were completed.

For the common 18 ensemble members, ensemble averaging
reduced six-hour forecast differences by approximately
65–77 percent relative to pooled member-level RMSE.

At six hours, domain-averaged ensemble spread differences
were within 2.25 percent for 19 of the 20 evaluated
variables.

Expanding the converted ensemble from 18 to 36 members
maintained similar large-scale atmospheric statistics
while increasing spread in several convective diagnostics.

Representative changes in domain-averaged spread
associated with ensemble expansion included:

| Variable | Spread change |
|---|---:|
| Maximum updraft helicity | +23.90% |
| Low-level updraft helicity | +18.64% |
| HAILCAST maximum hail diameter | +14.79% |
| Grid-scale precipitation accumulation diagnostic | +14.70% |
| Maximum hail diameter | +12.25% |
| Maximum updraft speed | +9.69% |
| Composite reflectivity | +5.09% |

Increased ensemble spread indicates additional forecast
diversity but does not independently establish improved
ensemble reliability.

## 9. Ensemble probability evaluation

Three ensemble configurations were evaluated:

- LEGACY18: historical 18-member ensemble.
- NEW18: first 18 members of the converted ensemble.
- NEW36: full converted 36-member ensemble.

Three comparisons were performed:

- Workflow effect: NEW18 minus LEGACY18.
- Expansion effect: NEW36 minus NEW18.
- Combined effect: NEW36 minus LEGACY18.

The evaluation included:

| Component | Number |
|---|---:|
| Meteorological variables | 9 |
| Threshold products | 33 |
| Forecast lead times | 7 |
| Neighborhood radii | 4 |
| Ensemble comparisons | 3 |
| Total statistical comparisons | 2,772 |

Neighborhood radii were 0, 9, 18, and 30 km.

For each member, neighborhood exceedance was defined
using the maximum field value within a circular
model-grid neighborhood.

Ensemble probability was calculated as the percentage
of members satisfying the threshold.

The nominal probability increments are 5.56 percentage
points for 18 members and 2.78 percentage points for
36 members.

The normalized probability similarity is defined as:

    S = 1 - sum((P_candidate - P_reference)^2)
            / sum(P_candidate^2 + P_reference^2)

The similarity is undefined when both probability
fields are zero everywhere.

This is a forecast agreement metric, not an
observation-based forecast skill score.

### 9.1 Neighborhood sensitivity

For active threshold products with defined similarity
at both radii, the mean six-hour probability similarities
were:

| Comparison | Native grid | 30-km neighborhood |
|---|---:|---:|
| Workflow | 0.4789 | 0.8483 |
| Expansion | 0.7307 | 0.8612 |
| Combined | 0.4607 | 0.8148 |

The substantial increase in neighborhood similarity
is consistent with localized spatial displacement
contributing to forecast differences.

### 9.2 Selected six-hour probability products

The following results apply to a 30-km neighborhood.

| Product | Workflow similarity | Expansion similarity | Combined similarity |
|---|---:|---:|---:|
| Composite reflectivity >= 40 dBZ | 0.9868 | 0.9936 | 0.9863 |
| Composite reflectivity >= 50 dBZ | 0.9678 | 0.9856 | 0.9713 |
| Updraft helicity >= 25 m2/s2 | 0.9356 | 0.9676 | 0.9481 |
| Updraft helicity >= 50 m2/s2 | 0.8276 | 0.9491 | 0.8601 |
| HAILCAST diameter >= 25.4 mm | 0.8897 | 0.9624 | 0.9167 |
| Maximum 10-m wind >= 20 m/s | 0.7724 | 0.9324 | 0.8586 |
| Maximum updraft >= 10 m/s | 0.9370 | 0.9786 | 0.9545 |
| Grid-scale precipitation >= 25 mm | 0.9763 | 0.9873 | 0.9757 |

### 9.3 Active-area probability RMSE

All values are in percentage points.

| Product | Workflow | Expansion | Combined |
|---|---:|---:|---:|
| Reflectivity >= 40 dBZ | 6.4439 | 4.4578 | 6.4013 |
| Reflectivity >= 50 dBZ | 7.0355 | 4.6296 | 6.3849 |
| Updraft helicity >= 25 m2/s2 | 5.3403 | 3.6837 | 4.5045 |
| Updraft helicity >= 50 m2/s2 | 5.2454 | 2.8911 | 4.3842 |
| HAILCAST >= 25.4 mm | 5.0561 | 2.8007 | 4.2177 |
| Maximum wind >= 20 m/s | 5.2873 | 2.9047 | 3.3502 |
| Maximum updraft >= 10 m/s | 7.6992 | 4.3936 | 6.2752 |
| Grid-scale precipitation >= 25 mm | 5.7725 | 4.0527 | 5.5348 |

The active area is defined separately for each comparison
as the union of grid points with nonzero probabilities
in either ensemble.

## 10. Spatial probability visualization

A total of 48 six-panel spatial probability comparison
figures were generated for eight representative threshold
products, three forecast lead times, and two neighborhood
radii.

The figures include:

1. Historical 18-member probability.
2. Converted 18-member probability.
3. Converted 36-member probability.
4. Workflow probability difference.
5. Ensemble expansion probability difference.
6. Combined probability difference.

All figures were saved in PNG and PDF formats.

Visual inspection of the figures is a separate review
activity from numerical statistical verification.

## 11. Independent statistical verification

Statistics independently calculated from the saved
probability count fields were compared with the original
probability statistics.

| Verification component | Result |
|---|---:|
| Independent comparison records | 144 |
| Primary statistical checks | 576 |
| Active grid count checks | 144 |
| Maximum absolute difference checks | 144 |
| Total checks | 864 |
| Finite matches | 816 |
| Matching undefined metrics | 48 |
| Consistency violations | 0 |

The maximum numerical differences were:

| Metric | Maximum difference |
|---|---:|
| RMSE | 8.881784197001e-16 |
| Active-area RMSE | 1.776356839400e-15 |
| Bias | 1.249000902703e-16 |
| Probability similarity | 2.220446049250e-16 |
| Active grid count | 0 |
| Maximum absolute difference | 1.421085471520e-14 |

All verification checks passed within the prescribed
floating-point tolerance.

## 12. Scientific conclusions

The controlled executable experiments establish exact
numerical reproducibility of the converted WRF forecast
workflow under the tested identical-input configurations.

The historical end-to-end forecast differences are
consistent with differences in analysis initialization
and boundary-condition treatment.

The converted workflow corrects the historical
boundary-condition update failure identified in the
evaluated case.

The ensemble statistical and probability evaluations
demonstrate substantial agreement with historical
forecast guidance, particularly at neighborhood scales.

The 36-member forecast configuration provides finer
nominal probability resolution and additional ensemble
diversity while maintaining generally consistent
neighborhood probability guidance.

These results support retaining the corrected
boundary-condition update procedure and the 36-member
forecast configuration.

## 13. Limitations and remaining validation

The scientific evaluation is based on a single CSP
forecast initialization and does not establish
generalized forecast equivalence or observational skill.

The historical and converted ensembles are not fully
independent. The converted 18-member ensemble is a subset
of the converted 36-member ensemble, and boundary
conditions are shared between member pairs.

The selected thresholds are diagnostic thresholds
rather than finalized operational product specifications.

Hourly samples of interval-based convective diagnostics
must not be interpreted as hourly maxima or full-forecast
swaths without additional temporal aggregation.

RAINNC represents accumulated grid-scale precipitation,
not necessarily total or forecast-only precipitation.

Additional validation is required for operational
half-hour initialization, overnight scheduling,
standard NCO COM integration, and other forecast cases.
## 14. Additional forecast integration validation

### 14.1 Scheduled three-hour forecast

The 1730 UTC forecast was initialized using the complete
36-member EnKF analysis for the CSP 2026110215 case.

| Item | Result |
|---|---:|
| DA continuation tasks completed | 112/112 |
| Forecast initialization | 202611021730 |
| Forecast ending time | 202611022030 |
| Forecast duration | 180 minutes |
| MPI tasks per member | 72 |
| Forecast members completed | 36/36 |
| Five-minute forecast products | 1332/1332 |
| WRF history products | 72/72 |
| Total forecast products | 1404/1404 |
| Ensemble completion receipt | Validated |

The 1700 UTC six-hour forecast and the 1730 UTC
three-hour forecast together produced 4104 forecast
files from 72 successful member integrations.

### 14.2 Full overnight forecast schedule

The operational schedule begins with data assimilation
at 1500 UTC and ends with the 0300 UTC analysis on
the following day.

Forecasts begin at 1700 UTC following a two-hour
data assimilation spin-up period.

Six-hour forecasts are initialized at the beginning
of each hour. Three-hour forecasts are initialized
at the intervening half-hour analysis times.

| Validation item | Result |
|---|---:|
| DA schedule | 49/49 |
| Forecast initialization schedule | 21/21 |
| Six-hour forecast initializations | 11 |
| Three-hour forecast initializations | 10 |
| Forecast ensemble size | 36 |
| Forecast configurations | 21/21 |
| Computational resource configurations | 21/21 |
| Invalid initialization rejection | 6/6 |
| Generated runtime namelists | 756/756 |
| Cross-midnight runtime namelists | 324 |
| Boundary-condition members | 18/18 |
| Final forecast ending time | 202611030900 |

The final boundary tendency interval provides coverage
through 0900 UTC on the following day.

### 14.3 Controlled overnight WRF integrations

Selected overnight integrations were conducted using
archived legacy analyses with validated boundary inputs.

| Initialization | Forecast end | Duration | Members | Products |
|---|---|---:|---|---:|
| 202611022330 | 202611030230 | 3 hours | 1 | 39 |
| 202611030300 | 202611030900 | 6 hours | 1, 5, 36 | 225 |

All four integrations completed successfully, including
boundary-condition updates, WRF integrations, and
forecast timestamp verification.

All 264 expected forecast products were generated.

These tests establish execution across midnight and
coverage through the ending time of the final forecast.
They do not constitute a complete overnight DA and
forecast workflow acceptance run.

## 15. Standard COM integration assessment

The forecast component is configured to publish products
under the standard WoFS COM hierarchy:

    COMROOT/wofs.YYYYMMDD/HH/REGION/FCST/YYYYMMDDHHMM/memNN/

The existing standard COM and controlled scientific
validation environments were inspected independently.

Both environments contain 18 REAL boundary-condition
members and 378 WPS met_em files.

The scientific boundary-condition comparison found:

| Comparison | Result |
|---|---:|
| Boundary members compared | 18/18 |
| Byte-identical members | 0/18 |
| Numerically identical members | 0/18 |
| Matching boundary timestamps | 18/18 |
| Matching corresponding variable inventories | 18/18 |
| Variable structural differences | 0 |
| Global metadata differences | 0 |
| Distinct numerically different variables | 97 |

The numerical differences include dry-air mass,
wind components, and associated boundary tendencies.

The standard COM and controlled validation REAL products
were generated in separate preprocessing experiments.
The precise cause and magnitude of their numerical
differences require further upstream investigation.

The validated forecast results were retained in their
original scientific validation environment to preserve
input provenance and avoid mixing inconsistent products.

No standard COM boundary-condition files were overwritten.

## 16. Final forecast component acceptance status

The forecast component has demonstrated:

- Configurable 36-member ensemble forecasts.
- Successful full-ensemble six-hour and three-hour runs.
- Controlled binary reproducibility for selected members.
- Exact historical numerical reproducibility for a
  controlled member-1 experiment.
- Correct forecast scheduling and date rollover.
- Successful selected-member overnight integrations.
- Scientifically consistent ensemble probability
  calculations and independently verified statistics.
- Standard COM path configuration and publication design.

Remaining system-level validation includes a complete
overnight DA-to-forecast execution using a consistent
standard COM input dataset, and investigation of the
numerical differences between the previously generated
standard COM and validation WPS/REAL products.

These remaining system integration activities are
distinct from the completed forecast component tests.

## F17 — Operational 18-member forecast validation

The default forecast ensemble size was restored to 18 members
to maintain consistency with CB-WoFS while preserving the
36-member data assimilation ensemble.

The first 18 EnKF analysis members were used for forecasting
with their corresponding physics templates and REAL boundary
condition members.

The optional 36-member forecast configuration remains supported.

### Experimental configuration

| Parameter | Value |
|---|---|
| Case | 20261102 |
| Domain | CSP |
| Platform | NOAA Ursa |
| DA cycling members | 36 |
| Forecast members | 18 |
| Boundary members | 18 |
| Forecast initializations | 1700 and 1730 UTC |
| Forecast durations | 6 and 3 hours |
| MPI tasks per member | 128 and 72 |

### Execution acceptance

| Initialization | Successful members | Forecast products |
|---|---:|---:|
| 1700 UTC | 18/18 | 1350 |
| 1730 UTC | 18/18 | 702 |
| Total | 36/36 | 2052 |

Both initializations produced complete aggregate forecast
receipts.

### F17B — Byte-level reproducibility

The 18-member forecasts were compared against the corresponding
first 18 members of the original 36-member forecast experiment,
using the previously validated E4 analyses and E3 boundary
condition inputs.

| Metric | Result |
|---|---:|
| Files compared | 2052 |
| Byte-identical files | 1981 |
| Files with byte differences | 71 |
| Byte-identical percentage | 96.54% |
| Comparison read errors | 0 |

All 71 differences occurred in member 18 of the 1700 UTC
six-hour forecast.

### F17C — NetCDF numerical reproducibility

All 71 differing files underwent variable-level and attribute
comparison.

| Metric | Result |
|---|---:|
| NetCDF files examined | 71 |
| Variable comparisons | 5822 |
| Identical variable values | 5822 |
| Different variable values | 0 |
| XTIME.description differences | 71 |
| XTIME.units differences | 71 |

The differences were confined to the XTIME description
and units attributes. All compared variable values,
including the numerical time coordinates, were identical.

The metadata differences involved the following strings:

- minutes since 0000-00-00 00:00:00
- minutes since 0000-00-00 00:**:00

The invalid time origins require separate investigation
for downstream NetCDF time interpretation.

### Conclusion

For the tested CSP case and both forecast initializations,
reducing the forecast ensemble from 36 to 18 members preserved
all compared numerical forecast fields for members 1 through 18.

The workflow retains independent DA and forecast ensemble
configuration and supports expanded forecast experiments.

### Validation provenance

| Experiment | Slurm job |
|---|---|
| Six-hour forecast | 29099562 |
| Three-hour forecast | 29099665 |
| Parallel byte comparison | 29102312 |

## F17 — CB-WoFS 18-member forecast validation

### Configuration

The forecast workflow was evaluated on NOAA Ursa using the
November 2, 2026, CSP case, consistent with the current CB-WoFS
ensemble configuration.

| Parameter | Value |
|---|---:|
| ENS_SIZE | 36 |
| NANALS | 36 |
| HRRRE_BCS | 18 |
| FCST_SIZE | 18 |
| Forecast members | 01–18 |
| Horizontal grid | 300 x 300 |
| Vertical levels | 50 |
| WRF time step | 15 seconds |

The first 18 analysis members were used to initialize the forecasts.
The 36-member data assimilation configuration was retained.

### F17A — Forecast execution

| Initialization (UTC) | Duration | MPI tasks/member | Slurm job | Result |
|---|---:|---:|---|---|
| 202611021700 | 6 hours | 128 | 29099562 | 18/18 PASS |
| 202611021730 | 3 hours | 72 | 29099665 | 18/18 PASS |

All 36 forecast executions completed successfully with exit code 0.

### Forecast output inventory

| Product | 1700 UTC | 1730 UTC |
|---|---:|---:|
| forecast_member.json | 18 | 18 |
| wrfout_d01 | 36 | 36 |
| wrfwof_d01 | 1314 | 666 |
| forecast_complete.json | 1 | 1 |
| Total WRF output files | 1350 | 702 |

### F17B — Byte-level reproducibility

The 18-member forecast outputs were compared against the corresponding
first 18 members of the previous 36-member forecast experiment.

Parallel comparison Slurm array job 29102312 was used.

| Metric | Result |
|---|---:|
| Total files compared | 2052 |
| Byte-identical files | 1981 |
| Files requiring numerical comparison | 71 |
| Missing files or comparison issues | 0 |

All byte differences occurred in member 18 of the 1700 UTC forecast.
All 702 files from the 1730 UTC forecast were byte-identical.

### F17C — Numerical reproducibility

All 71 files with byte differences underwent additional NetCDF
variable and attribute comparisons.

| Metric | Result |
|---|---:|
| Files compared | 71 |
| Variable comparisons | 5822 |
| Identical variable comparisons | 5822 |
| Different variable comparisons | 0 |
| Attribute differences | 142 |

The differences were confined to the following attributes.

| Attribute | Differences |
|---|---:|
| XTIME.description | 71 |
| XTIME.units | 71 |

The reference attribute contained `minutes since 0000-00-00 00:00:00`.
The new attribute contained `minutes since 0000-00-00 00:**:00`.

The XTIME metadata discrepancy requires separate investigation,
particularly for downstream applications that decode time coordinates.
No numerical forecast field differences were detected.

### Conclusion

The 18-member forecast configuration successfully reproduced all
numerical forecast field values from the corresponding members of
the previous 36-member experiment for both initialization times.

The default forecast ensemble size is 18, consistent with CB-WoFS.
The cycling ensemble size remains 36. Configurable forecast ensemble
sizes and all 36 member-specific forecast templates are retained.

Full-file bitwise reproducibility remains subject to the documented
XTIME metadata exception.
