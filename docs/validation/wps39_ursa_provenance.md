# WPS 3.9.0.1 Ursa Build Provenance

## Objective

Align the WoFS WPS implementation with the WPS 3.9.0.1
configuration used in the cb-WoFS reproduction experiments.

## Source repository

Repository:
https://github.com/JianpingHuang-NOAA/frdd-wofs-WPS

Branch:
feature/cbwofs-3.9.0.1-ursa

Pinned revision:
4c8a89bfc0914e5a663601eddc97793eead35feb

Git description:
v3.9.0.1-5-g4c8a89b

NSSL source baseline:
f6b31d6

## Ursa compatibility changes

- ae8e2cc: Port NSSL WPS v3.9.0.1 build configuration to Ursa.
- 4c8a89b: Fix WPS v3.9.0.1 compatibility with JasPer 2.x.

## Previous workflow dependency

40e6a3115d25cbf21241bbc6e2d5f231f146f596

## Build configuration

- Platform: NOAA Ursa
- Build date: 2026-12-30
- Slurm job: 30776360
- Configuration option: 19
- Compiler configuration: Intel dmpar
- GRIB2 support: enabled
- WRF library verification: PASS
- Build status: COMPLETED
- Exit code: 0:0
- Elapsed time: 57 seconds
- Standard error: empty

## Build directory

staging/WPS39_build_20261230_010111_4013521

## Executable SHA256 checksums

geogrid.exe:
ce1871f1ed2006a55328ec07fddb1d77b685c2a5dfb4e7bb05024efdf71a3eb3

ungrib.exe:
7f0b8065156a83cf6c7508128651d7b100697dec56cc18d48a7783aa9d6f14ae

metgrid.exe:
2c02f09feecfdd671e8c82c89c5fb2d8db163977294da9d81c188cd2099b1617

## Source publication

The compatibility branch was published to the workflow
developer's GitHub fork on 2026-12-30.

The remote branch revision was verified to match the
local source revision exactly.

Externals.cfg now pins the published revision.

## Scientific validation context

The B09 GEFS and B12 regional boundary experiments
invoke WPS 3.9 executables through WPS39_BUILD.

The B12 regional metgrid validation requires:

- 51 atmospheric levels
- 9 soil temperature levels
- 9 soil moisture levels

The historical execution scripts reference WPS39_BUILD.
Its expanded value at historical job submission has not
yet been independently recovered.

The build checksums above describe the successful
candidate build selected for workflow integration.

## Acceptance scope

Source publication and compilation: PASS.

Integrated workflow installation and runtime
validation remain separate acceptance steps.

## Standard build binary reproducibility

The executables produced by standard build job 30833314
were compared against the previously installed and
scientifically validated WPS executables.

| Executable | SHA256 | Result |
|---|---|---|
| geogrid.exe | ce1871f1ed2006a55328ec07fddb1d77b685c2a5dfb4e7bb05024efdf71a3eb3 | PASS |
| ungrib.exe | 7f0b8065156a83cf6c7508128651d7b100697dec56cc18d48a7783aa9d6f14ae | PASS |
| metgrid.exe | 2c02f09feecfdd671e8c82c89c5fb2d8db163977294da9d81c188cd2099b1617 | PASS |

Comparison method:
- SHA256 checksum comparison.
- Direct byte-for-byte comparison using cmp.

Final results:
- Executables compared: 3
- Bitwise identical: 3
- Different: 0
- Final result: PASS

The existing scientifically validated executables
are retained without replacement.

The standard WPS build reproduces the validated
WPS binaries using the pinned source revision,
verified configuration option, module environment,
and existing WRF build libraries.

## Standard WPS build acceptance

Validation date: 2026-12-30.

WPS source revision:
4c8a89bfc0914e5a663601eddc97793eead35feb

The standard build_wps_ursa.sh script successfully
compiled WPS 3.9.0.1 using existing WRF build libraries.

Build configuration:

- WPS_CONFIG_OPTION: 19.
- Intel dmpar with GRIB2 support.
- Standard ursa_wps module environment.

Slurm acceptance:

- Job ID: 30833314.
- State: COMPLETED.
- Exit code: 0:0.
- Elapsed time: 55 seconds.
- Standard error: empty.
- geogrid.exe: PASS.
- ungrib.exe: PASS.
- metgrid.exe: PASS.

Build directory:
staging/w14_standard_wps_r5.OF6suQxS/WPS

All three executables are bitwise identical to the
previously validated executables.

The verified configuration option is provided by
versions/build.ver for subsequent standard builds.

This acceptance covers isolated WPS compilation
using existing WRF libraries, not a fresh full-system
build.
