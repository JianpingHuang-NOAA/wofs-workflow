# BC_PREP Soil-Field Configuration and Validation

## 1. Purpose

Ensure that perturbed HRRR boundary-condition GRIB2
products contain the complete soil-temperature and
soil-moisture fields required by the WoFS WPS workflow.

The implementation prevents incomplete or duplicate
soil records from being published to the working
output directory or COM.

## 2. Configuration

The default configuration in parm/bc_prep/config.yaml is:

    perturb:
      soil_from_wrfprs: 1

Supported values:

- 0: Retain soil fields from the native HRRR input.
- 1: Replace native soil fields with WRFPRS soil fields.

The environment variable SOIL_FROM_WRFPRS can override
the YAML configuration.

Only values 0 and 1 are accepted.

## 3. Required Soil Fields

Each perturbed HRRR GRIB2 product must contain nine
unique TSOIL records and nine unique SOILW records.

Required depths in meters:

    0
    0.01
    0.04
    0.10
    0.30
    0.60
    1.00
    1.60
    3.00

The total required soil inventory is 18 records.

When SOIL_FROM_WRFPRS=1, existing native TSOIL and
SOILW records are removed before the replacement
WRFPRS soil records are inserted.

## 4. Implementation

Modified files:

- parm/bc_prep/config.yaml
- jobs/JWOFS_BC_PREP_PERTURB
- ush/perturb_hrrr.ksh

New utility:

- ush/validate_bc_soil_grib.py

The validator checks:

- Required soil-temperature depths.
- Required soil-moisture depths.
- Missing soil records.
- Duplicate soil records.
- Unexpected soil depths.
- Consistency of soil-record forecast times.

Validation is performed before the isolated PERTURB
runner publishes the working product and stages it
to COM.

A failed validation terminates the application with
a nonzero exit code.

## 5. Scientific Regression Case

Platform: NOAA Ursa

WoFS initialization: 2026110215
HRRR initialization: 2026110212
HRRR forecast hour: 03
Ensemble member: 01
WPS domain: CSP

Recovered historical HRRR and GEFS inputs were used
to construct controlled regression experiments.

### 5.1 Historical GRIB2 Comparison (C7)

Total GRIB2 records: 1152

- Bitwise-identical records: 1141
- Numerically different records: 11
- Bitwise-identical TSOIL records: 9
- Bitwise-identical SOILW records: 9

The remaining atmospheric differences were small
but were not bitwise identical.

### 5.2 WPS METGRID Comparison (C7)

RMSE against historical legacy METGRID output:

| Variable | Original feature | Reconstructed |
|----------|-----------------:|--------------:|
| GHT      | 7.98812E-02      | 0.00000E+00   |
| RH       | 2.16002E+00      | 2.02443E-04   |
| SPECHUMD | 1.97662E-05      | 1.15934E-08   |
| TT       | 2.51308E-03      | 2.24216E-05   |
| UU       | 4.57842E-03      | 2.35192E-05   |
| VV       | 3.19897E-03      | 1.36407E-07   |

Both reconstructed soil-temperature and soil-moisture
arrays matched the historical legacy output exactly.

The reduction in atmospheric differences resulted
from the controlled reconstruction of upstream
inputs, rather than the soil configuration change
alone.

### 5.3 WRF REAL Comparison (C7)

A controlled REAL experiment replaced the first
of 19 hourly METGRID inputs while retaining the
remaining 18 historical METGRID inputs.

The legacy-control boundary file matched the
historical legacy boundary file bitwise.

The reconstructed-input experiment completed
successfully but retained numerical differences:

| Output | Total variables | Exact | Different |
|--------|----------------:|------:|----------:|
| wrfinput_d01 | 323 | 306 | 17 |
| wrfbdy_d01   | 195 | 121 | 74 |

No variable-shape, mask, or nonfinite-value
differences were reported.

## 6. Production Regression (C8)

Ten soil-inventory unit tests passed.

Five isolated PERTURB regression experiments were
completed with COM staging enabled.

| Case | Native soil | WRFPRS soil | Flag | Result |
|------|-------------|-------------|-----:|--------|
| A | Complete | Not used | 0 | PASS |
| B | Incomplete | Complete | 1 | PASS |
| C | Complete | Complete | 1 | PASS |
| D | Incomplete | Not used | 0 | Expected rejection |
| E | Incomplete | Incomplete | 1 | Expected rejection |

Slurm jobs:

    A: 28301056
    B: 28301057
    C: 28301058
    D: 28301059
    E: 28301060

All five regression jobs completed successfully.

Cases A, B, and C produced bitwise-identical
working and COM products matching the C7
reconstructed reference.

Common SHA256 checksum:

    7537941d746a0c8fc6770ed1c6dc797bd862cbf2de4d07052fd05772aeef1d90

Cases D and E correctly rejected incomplete soil
inventories without publishing working or COM
products.

## 7. Acceptance and Limitations

The soil-field correction and inventory validation
passed the controlled unit and runtime regression
tests on Ursa.

The recommended default is SOIL_FROM_WRFPRS=1.

The regression used recovered historical inputs
rather than the original raw HRRR archive.

The results establish correctness for the tested
member and forecast hour, not full-ensemble or
operational-mode acceptance.

Additional representative members, forecast hours,
and current raw HRRR products should be included
in subsequent broader workflow acceptance testing.
