# BC_PREP Full Soil Profile Validation

## Objective

Align WoFS BC_PREP soil-field handling with the validated
cb-WoFS reproduction experiments and prevent incomplete
or duplicated soil profiles from entering regional WPS.

## Implementation

- Default SOIL_FROM_WRFPRS to 1.
- Remove native TSOIL and SOILW before inserting WRFPRS
  soil fields.
- Require nine soil temperature and nine soil moisture
  records in full-soil mode.
- Validate soil depths, initialization time, forecast
  valid time, and absence of duplicate records.
- Reject invalid full-soil products before publication.
- Retain explicit SOIL_FROM_WRFPRS=0 legacy behavior
  with warnings about incomplete soil profiles.

## Validation case

- Platform: NOAA Ursa
- Domain: CSP
- WoFS cycle: 2026110215
- HRRR initialization: 2026110212
- Ensemble member: 01
- Forecast hour: 03
- Valid time: 202611021500
- Validation date: 2026-12-30

## Input validation

- HRRR input availability: 52/52 PASS.
- WRFPRS forecast hours F00-F25: 26/26 PASS.
- WRFPRS soil records: 468/468 PASS.
- Nine TSOIL and nine SOILW records per forecast hour.
- Sampled native HRRR files contained zero TSOIL records
  and only two SOILW records.

## Regression tests

- Configuration regression: 87/87 PASS.
- Synthetic soil validator tests: 8/8 PASS.
- Shell syntax and git diff checks: PASS.

## Scientific reproducibility

The updated BC_PREP implementation was executed using
the previously validated B09 GEFS inputs and historical
HRRR inputs.

Reference experiment:
gefs_b11_hrrr_fullperiod.xOLanJID

Updated implementation:
w14_bc_soil_m01_f03.FDQdv49d

Both products contain 1,186,953,726 bytes.

SHA256 for both products:
a485fb2908efe4e054072267ec3acfb98c2d5b35070fe92006128dba7ec655b1

Binary comparison: PASS.

## Original WRFPRS soil-field comparison

TSOIL SHA256:
0b14bd507698610089790e8cf8b703e1ab08345ace7e712785fd918be84809a8

SOILW SHA256:
1f749bf6365e0d282b6265a42069bd6b56eb183d14098ea825b92d2e59f4c920

Both soil variables are bit-for-bit identical to the
original HRRR WRFPRS source records.

## Acceptance scope

The updated implementation reproduces the previously
validated B11 product exactly for member 01, F03.

The complete WRFPRS input period was validated for soil
coverage. The updated implementation was not rerun for
every ensemble member and forecast hour.

Legacy mode retains its explicit configuration option;
complete soil profiles are not guaranteed in legacy mode.

Result: PASS within the documented validation scope.

## Retrospective WRFPRS staging acceptance

Validation date: 2026-12-30.

The retrospective staging utility stages HRRR native
and pressure-level GRIB2 inputs for forecast hours F00-F25.

HRRR_WRFPRS_SRC optionally overrides the pressure-level
archive source. By default, pressure-level inputs are
read from the native HRRR archive directory.

HRRR_WRFPRS_DIR is exported in retro_inputs.env.

| Case | Archive layout | Expected | Staged | Result |
|---|---|---:|---:|---|
| 2026121415 Florida | Colocated | 288 | 288 | PASS |
| 2026110215 CSP | Separate | 288 | 288 | PASS |

For each case:

- Created entries: 251.
- Skipped entries: 37.
- Total manifest records excluding header: 288.
- HRRR native inputs: 26.
- HRRR pressure inputs: 26.
- HRRR input link validation: PASS.
- Staging acceptance receipt: PASS.

Validation directory:
w14_retro_staging.3lSzNLYV

Both supported HRRR archive layouts passed acceptance.
