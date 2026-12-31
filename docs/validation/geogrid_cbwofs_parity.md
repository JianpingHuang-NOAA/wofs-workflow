# Regional GEOGRID parity with cb-WoFS

## 1. Objective

Reproduce the geographical and static fields generated
by cb-WoFS using the NCO-style WoFS v1.0 workflow on Ursa.

Validation case:

- Initialization: 2026110215 UTC
- Domain: CSP
- WPS version: 3.9.0.1
- WPS source commit:
  4c8a89bfc0914e5a663601eddc97793eead35feb
- Geographical resolution: modis_lai+default

## 2. Reviewer findings

The initial HPC GEOGRID output contained 78 variables.
All common fields matched cb-WoFS, but four geographical
fields were missing:

- CANFRA
- IMPERV
- CLAYFRAC
- EROD

The corresponding geographical dataset directories
existed on Ursa but were empty.

Because these fields were marked optional in GEOGRID.TBL,
GEOGRID completed successfully without producing them.

## 3. Required geographical datasets

The following datasets are required for regional
cb-WoFS geographical parity, in addition to the
existing WPS geographical data collection.

| Field | Required dataset directory | Recovery source |
|---|---|---|
| CANFRA | nlcd2011_can_ll_9s | NCAR WPS geographical data |
| IMPERV | nlcd2011_imp_ll_9s | NCAR WPS geographical data |
| CLAYFRAC | clayfrac_5m | Existing WPS v3 geographical data |
| EROD | erod | Existing WPS v3 geographical data |

Each dataset directory must contain a readable,
nonempty index file and its associated geographical
data tiles.

### NCAR download locations

https://www2.mmm.ucar.edu/wrf/src/wps_files/nlcd2011_can_ll_9s.tar.bz2

https://www2.mmm.ucar.edu/wrf/src/wps_files/nlcd2011_imp_ll_9s.tar.bz2

### Downloaded archive SHA256 checksums

CANFRA:

ae45a9181cc53490e5475051594632ece6d384f827332b4cee8e5bb48695b01c

IMPERV:

036c303336da429848e5faec3c15be71226f5eb9ae92b6557abfd3578e9c0f7e

## 4. Runtime geographical data configuration

Set WPS_GEOG_DATA_PATH to the geographical data root
before submitting the regional GEOGRID job.

The validated geographical resolution remains:

    geog_data_res = 'modis_lai+default'

A permanent shared geographical data location should
be established for operational deployment.

User-specific scratch paths must not be hardcoded
into the workflow configuration.

## 5. WPS 3.9.0.1 geographical path-length limitation

During the G15 validation, a geographical data path
of 141 characters caused the following runtime error:

    forrtl: severe (66):
    output statement overflows record,
    unit -5, file Internal Formatted Write

The failure occurred immediately after GEOGRID
parsed the GEOGRID.TBL entries.

The problem was resolved by using a real geographical
root directory with a shorter, 46-character path.
Individual geographical dataset directories were
symbolically linked to their actual locations.

A symbolic link for the root directory alone was
insufficient because the namelist generator resolves
the root path before writing namelist.wps.

The exact internal WPS path-length limit has not
been established.

No WPS executable or GEOGRID.TBL modification was
required to resolve this failure.

## 6. Successful GEOGRID execution

Validation experiment: G15

- Slurm job: 30841566
- Execution date: 2026-12-30
- Job state: COMPLETED
- Exit code: 0:0
- Elapsed time: 00:01:56
- Standard error: empty
- Output size: approximately 103 MiB
- GEOGRID_SUCCESS receipt: present

All four recovered geographical fields were
successfully processed and published.

## 7. Scientific validation

Decoded NetCDF variable values, masks, shapes,
variable dimensions and reference dimension sizes
were compared against two reference products.

| Metric | Previous HPC | Original cb-WoFS |
|---|---:|---:|
| Reference variables | 78 | 82 |
| Candidate variables | 82 | 82 |
| Identical variables | 78 | 82 |
| Different variables | 0 | 0 |
| Missing variables | 0 | 0 |
| Additional variables | 4 | 0 |
| Reference dimension errors | 0 | 0 |
| Result | PASS | PASS |

All 78 previously validated HPC variables remained
numerically identical.

All 82 variables in the corrected GEOGRID output
were numerically identical to the original cb-WoFS
GEOGRID output.

### Recovered field statistics

| Field | Minimum | Maximum | Mean | Nonzero values |
|---|---:|---:|---:|---:|
| CANFRA | 0 | 99.30311584 | 20.9596653 | 86345 |
| IMPERV | 0 | 79.75279236 | 1.274472713 | 89402 |
| CLAYFRAC | 0 | 0.5699999928 | 0.2265821546 | 89762 |
| EROD | 0 | 0.02549999952 | 0.0004300307482 | 16302 |

The reference and candidate statistics were identical.

### Final acceptance results

    HPC_REGRESSION=PASS
    CB_WOFS_PARITY=PASS
    OVERALL_RESULT=PASS

## 8. Output provenance

Corrected HPC GEOGRID SHA256:

25b6b621fb7509c1f209111fba4600115a20afc5fd7f6c485b7c28ab8606af62

Previous HPC GEOGRID SHA256:

c9bed4e2b949f1b91cbe861729aa587c728c739a7f0628143cb8f4822f70c517

Original cb-WoFS GEOGRID SHA256:

222c1eea50553373007a9da58245e2af60db9d18a888235a3c54ce869793c6dd

## 9. Validation scope and limitations

This experiment establishes exact decoded numerical
parity for all 82 GEOGRID variables for the November 2,
2026 CSP domain.

It does not establish:

- Binary NetCDF file identity.
- Complete NetCDF metadata identity.
- Global identity of the geographical source datasets.
- Numerical parity for other WoFS domains.
- Full-ensemble METGRID, REAL, DA or forecast parity.

The validated G15 GEOGRID product can be reused for
RUN2 for the same CSP domain configuration.

## 10. Remaining operational requirements

- Establish a permanent shared geographical data root.
- Add geographical dataset preflight validation.
- Require CANFRA, IMPERV, CLAYFRAC and EROD in
  regional GEOGRID output before successful publication.
- Document the geographical path-length workaround.
- Complete full-ensemble ICBC validation.

## Subsequent RUN2 integration validation

The recovered geographical configuration was adopted
for the full-ensemble RUN2 IC/BC experiment.

The regional METGRID and REAL stages subsequently
completed for all IC and BC members.

See [Full-ensemble IC/BC validation](run2_full_ensemble_icbc.md)
for the downstream validation results and scientific
comparison scope.
