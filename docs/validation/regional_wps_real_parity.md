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
