# Regional WPS and REAL Configuration Alignment

## Validation case

- Case: 2026110215
- Domain: CSP
- Reference: cb-WoFS reproduction experiments

## Regional WPS changes

- Pin the Ursa-compatible WPS 3.9.0.1 source.
- Install the validated GEOGRID.TBL and METGRID.TBL.
- Preserve the Vtable corrections merged through PR13.
- Set geog_data_res to modis_lai+default.

## Geographic data portability

WPS_GEOG_DATA_PATH overrides geogrid.geog_data_path
in parm/wps/config.yaml.

The tracked default is null until a permanent shared
geographic dataset location is established.

The geographic dataset used in the validation experiments
remains unchanged.

## Terrain smoothing

Previous regional configuration:

    smooth_cg_topo = .true.,

Validated regional IC and BC configuration:

    smooth_cg_topo = .false.,

Reference experiments:

- final_member01.jwHCnQOX/real_ic/namelist.input
- b14_real_bc.i3vsbeTx/namelist.input

Both reference namelists specify smooth_cg_topo=.false.

The three regional member-template families are aligned:

- parm/wrf/namelists
- parm/wrf/namelists.WOFS
- parm/wrf/namelists.WOFS.fcst

Each family contains 36 member templates.

The upstream GEFS REAL namelist is intentionally unchanged:

    parm/bc_prep/real.nl.32and4levels

## Acceptance scope

The regional IC and BC reference settings have been recovered
from the completed scientific experiments.

The broader template alignment, geographic path override,
standard installation procedure, and integrated runtime
configuration require final regression validation.

## Geographic configuration regression

Validation date: 2026-12-30.

All six geographic configuration regression tests passed:

- Environment variable override.
- YAML fallback.
- Environment precedence over YAML.
- Missing configuration rejection.
- Nonexistent geographic directory rejection.
- Geographic resolution selection.

The CSP 2026110215 namelist was generated successfully
using the original domain runtime configuration.

Validated settings:

- Grid: 301 x 301.
- Horizontal spacing: 3000 m.
- Projection: Lambert conformal.
- Reference latitude: 36.14885.
- Reference longitude: -97.16102.
- Geographic resolution: modis_lai+default.
- Geographic dataset selected through WPS_GEOG_DATA_PATH.
- Regional tables selected from fix/WPS/WOFS.

Generated namelist SHA256:

1429c0edb6842c9dd4514cd59105ccb281e7e84f87f3f4f3bb04d27edd908e5c

These tests validate geographic configuration and namelist
generation. Standard launcher execution and geographic
NetCDF product equivalence require separate acceptance.

## Standard GEOGRID launcher acceptance

Validation date: 2026-12-30.

Case: CSP 2026110215.

The standard workflow launcher
workflow/shell/wps/jwofs_wps_geogrid.sh
was executed using the pinned WPS 3.9.0.1 executable,
updated regional tables, and WPS_GEOG_DATA_PATH.

Results:

- Slurm job: 30832716.
- Job state: COMPLETED.
- Exit code: 0:0.
- Total elapsed time: 00:01:40.
- GEOGRID execution time: 00:01:36.
- GEOGRID MaxRSS: 1754356K.
- Standard error: empty.
- GEOGRID_SUCCESS publication receipt: PASS.
- Geographic configuration propagation: PASS.
- Published geographic product: approximately 100 MB.

Reference product:
final_member01.jwHCnQOX/products/GEOGRID/geo_em.d01.nc

Integrated validation:
w14_integrated_regression.q4q9vEYF/geogrid.VomOhWhS

SHA256 for both geographic products:

c9bed4e2b949f1b91cbe861729aa587c728c739a7f0628143cb8f4822f70c517

Binary comparison: PASS.

The standard GEOGRID workflow reproduces the previously
validated geographic product bit-for-bit.

Acceptance scope: CSP 2026110215 using the validated
geographic dataset and installed WPS 3.9.0.1 executable.
Fresh executable compilation is a separate acceptance item.

Result: PASS.

## Standard ICBC workflow integration acceptance

Validation date: 2026-12-30.

### Test scope

- Initialization: 2026110215.
- Regional domain: CSP.
- Ensemble member: 01.
- IC valid time: 2026-11-02 15 UTC.
- BC coverage: 2026-11-02 15 UTC through
  2026-11-03 12 UTC, inclusive.
- BC inventory: 22 hourly records.
- Standard workflow launchers used for GEOGRID, UNGRIB,
  METGRID, and REAL.
- SENDCOM=YES and KEEPDATA=YES during validation.
- Validated morning ICBC experiments used as the reference.

### Standard workflow execution

| Task | Slurm job | Result |
|---|---|---|
| GEOGRID | 30832716 | PASS |
| UNGRIB IC | 30833636 | PASS |
| UNGRIB BC | 30833635 | PASS |
| METGRID IC | 30835964 | PASS |
| METGRID BC | 30835913 | PASS |
| REAL IC | 30836253 | PASS |
| REAL BC | 30836252 | PASS |
| Scientific comparison | 30836442 | PASS |

All required METGRID and REAL products were successfully
generated, validated, and published to COM.

All 23 METGRID files contain 51 atmospheric levels,
nine soil temperature levels, and nine soil moisture levels.

### Scientific variable comparison

| Product | Files | Identical variables | Attribute differences |
|---|---:|---:|---:|
| METGRID IC | 1 | 127/127 | 0 |
| METGRID BC | 22 | 2794/2794 | 0 |
| REAL IC | 1 | 323/323 | 2 |
| REAL BC | 1 | 195/195 | 2 |
| Total | 25 | 3439/3439 | 4 |

- Files compared: 25.
- Files failed: 0.
- Variable differences: 0.
- Dimension differences: 0.
- Final scientific variable comparison: PASS.

The comparison checks exact equality of decoded NetCDF
variable values, variable structures, and missing-value masks.
It does not require binary file equality.

### REAL attribute differences

The four global attribute differences are:

| Product | Attribute | Reference | Standard |
|---|---|---:|---:|
| REAL IC | RA_LW_PHYSICS | 1 | 4 |
| REAL IC | RA_SW_PHYSICS | 1 | 4 |
| REAL BC | RA_LW_PHYSICS | 1 | 4 |
| REAL BC | RA_SW_PHYSICS | 1 | 4 |

The standard workflow uses the member-specific radiation
configuration consistent with PR #10. Member 01 uses
RRTMG longwave and shortwave radiation.

No scientific variable differences were detected in either
REAL product. The standard radiation settings are retained.

These results do not establish forecast equivalence between
different radiation physics configurations.

### Acceptance scope and limitations

The standard workflow reproduces the validated reference
ICBC scientific fields exactly for CSP member 01.

This test supports review of the WPS, REAL, and BC_PREP
workflow changes. It does not constitute full-ensemble
validation or direct scientific equivalence to cb-WoFS.

Full-ensemble and multi-domain reproduction experiments
remain separate follow-up validation activities.

## Production deployment requirements

### UNGRIB resource configuration

The standard member 01 integration test completed with
the original 10G memory and 30-minute walltime settings.

| Stage | Slurm job | Elapsed | Maximum reported step RSS |
|---|---|---|---|
| IC | 30833636 | 00:01:15 | 10410640K |
| BC | 30833635 | 00:29:24 | 10467588K |

The BC job completed with only 36 seconds of walltime
remaining. Both stages approached the original memory
allocation.

The recommended production resource defaults are:

| Stage | Memory | Walltime | Partition | QOS |
|---|---|---|---|---|
| IC | 16G | 00:30:00 | u1-compute | batch |
| BC | 16G | 01:00:00 | u1-compute | batch |

These defaults provide additional resource margins and
are configurable through parm/wps/config.yaml.

Full-ensemble concurrent resource requirements remain
subject to operational validation.

BC UNGRIB also requires substantial temporary disk
space. The 22-hour member 01 test produced approximately
156 GB of final intermediate data, with a potential
temporary footprint of approximately 304 GB before
publication.

Production runs should use SENDCOM=YES and KEEPDATA=NO.
KEEPDATA=YES should be reserved for debugging and
validation.

### Geographic dataset

The validated regional geographic dataset was located at:

    /scratch4/NCEPDEV/stmp/Jianping.Huang/geog_cb

This is a validation dataset location, not a permanent
operational dependency.

Production deployments must provide a compatible
geographic dataset and configure WPS_GEOG_DATA_PATH
or geogrid.geog_data_path.

The regional geographic resolution is:

    modis_lai+default

A permanent shared geographic dataset location must
be established before operational deployment.

### Existing FIX installation upgrade

The regional WPS tables are maintained under:

    parm/wps/tables

The installed regional tables are located under:

    fix/WPS/WOFS

The FIX installer intentionally refuses to overwrite
existing tables that differ from the repository.

For existing installations:

1. Stop workflow submissions and allow active jobs to finish.
2. Confirm the FIX directory is owned by the installation
   and is not a shared or symbolic-link directory.
3. Back up the existing regional WPS table directory.
4. Move the old regional table directory aside.
5. Run the standard FIX installer to install the new tables.
6. Verify all four installed tables against the repository.
7. Restore the backup if installation or verification fails.

Do not overwrite shared FIX resources in place.

The four installed regional WPS tables were verified
against the repository using SHA256 checksums and exact
file comparisons.

The WPS executables must also be rebuilt or installed
from the pinned WPS 3.9.0.1 source revision documented
in Externals.cfg.

### UNGRIB submission regression verification

A mocked sbatch regression test was completed on
2026-12-30 using the standard UNGRIB submission script.

| Stage | Members | Memory | Walltime | Partition | QOS |
|---|---:|---|---|---|---|
| BC | 18 | 16G | 01:00:00 | u1-compute | batch |
| IC | 36 | 16G | 00:30:00 | u1-compute | batch |

Both stage-specific resource configurations and ensemble
array sizes were correctly passed to sbatch.

No actual Slurm jobs were submitted during this test.

Result: PASS.

This test verifies submission argument propagation.
It does not establish full-ensemble resource performance.

## Subsequent full-ensemble validation

The member 01 validation described above was followed
by the full-ensemble RUN2 reproduction experiment
for 2026110215 CSP.

All 36 regional REAL IC products and 18 regional REAL
BC products passed validation. Regional UNGRIB,
METGRID and REAL production QOS defaults are now
batch.

See [Full-ensemble IC/BC validation](run2_full_ensemble_icbc.md)
for the expanded validation scope, GEFS preprocessing
corrections, scientific comparison and remaining
exceptions.
