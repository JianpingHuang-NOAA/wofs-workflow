# RUN240 GSI/EnKF scientific validation

## 1. Objective

Evaluate the updated WoFS v1.0 GSI/EnKF data assimilation
workflow on NOAA Ursa and improve reproducibility relative
to the cloud-based WoFS (cb-WoFS) reference experiment.

RUN240 incorporates the scientific configuration updates
from PR15 and the workflow integration corrections needed
for cycle-dependent observation handling.

## 2. Experiment configuration

| Parameter | Value |
|---|---|
| Platform | NOAA Ursa |
| Reference case | 2026110215 |
| Domain | CSP |
| Ensemble size | 36 |
| DA interval | 15 minutes |
| Analysis cycles | 1500, 1515, 1530 UTC |
| Cycling end times | 1515, 1530, 1545 UTC |
| Comparison baseline | RUN239 |
| Reference | cb-WoFS |
| Validated DA commit | b4fbfd8 |

## 3. Observation configuration

| Observation | 1500 | 1515 | 1530 |
|---|---|---|---|
| Radar reflectivity | Yes | Yes | Yes |
| Radial velocity | No | No | No |
| Cloud water path | Yes | Yes | Yes |
| ABI G16 | Yes | Yes | Yes |
| OKMesonet | Yes | Yes | Yes |
| PREPBUFR | No | Yes | No |

ABI is configured for passive handling.

The HH:15 PREPBUFR input uses the corresponding HH:00
source file, following the retrospective experiment policy.

Selection is explicit for each analysis cycle.
Unselected observation products are not required.

## 4. Comparison coverage

The atmospheric-field evaluation completed:

- 108 comparison reports.
- 14,520 records with OK status.
- 198 ensemble-summary entries with FULL coverage.
- 36 ensemble members for the reported atmospheric fields.

The initial 1500 UTC prior RMSE values relative to cb-WoFS
were identical between RUN239 and RUN240 for all 13
reported atmospheric variables.

This provides a consistent initial comparison baseline,
but does not establish bitwise identity.

## 5. Analysis comparison

The following values represent percentage reductions
in RMSE relative to cb-WoFS from RUN239 to RUN240.

Positive values indicate improved agreement with cb-WoFS.

| Variable | 1500 UTC | 1515 UTC | 1530 UTC |
|---|---:|---:|---:|
| U | 5.273 | 5.535 | 4.550 |
| V | 10.680 | 5.468 | 7.786 |
| W | N/A | 4.035 | 1.935 |
| T | 9.107 | 7.509 | 5.341 |
| P | 0.000 | 30.992 | 20.222 |
| PSFC | 0.000 | 35.347 | 21.540 |
| QVAPOR | 9.668 | 8.828 | 14.401 |

The results show improved agreement in wind, temperature,
pressure and water vapor fields across the three analyses.

## 6. WRF cycling background comparison

Percentage reductions in RMSE relative to cb-WoFS:

| Variable | 1500-1515 | 1515-1530 | 1530-1545 |
|---|---:|---:|---:|
| U | 6.706 | 5.167 | 4.516 |
| V | 8.146 | 5.263 | 6.194 |
| W | 4.745 | 1.904 | 1.495 |
| T | 7.102 | 3.877 | 4.723 |
| P | 30.992 | 20.222 | 22.039 |
| PSFC | 35.347 | 21.540 | 22.852 |
| QVAPOR | 7.905 | 8.269 | 14.624 |
| REFL_10CM | 1.871 | 0.185 | 0.044 |

The improved agreement persists through the three
WRF cycling integrations.

Not every atmospheric field improves. Small increases
in RMSE occur for some hydrometeor fields, including
a 0.286 percent increase for QICE during the final
cycling integration.

## 7. Software regression validation

The release regression suite completed all 30 tests
successfully on NOAA Ursa.

Coverage includes:

- Explicit cycle-dependent observation selection.
- Mandatory DBZ selection.
- PREPBUFR timing restrictions.
- OKMesonet metadata requirements.
- ABI G16 naming and confirmation requirements.
- Missing and empty observation inputs.
- Multiple conventional observation namelist rows.
- Preservation of selected namelist row settings.
- Observation snapshot byte identity and reuse.
- Rejection of changed or unexpected snapshot contents.
- Preflight validation without snapshot publication.

The validated scientific namelists and core DA
implementation remain unchanged from commit b4fbfd8.

## 8. Scientific interpretation and limitations

RUN240 improves agreement with the cb-WoFS reference
relative to RUN239 for the principal atmospheric fields.

These results support integration of the RUN240 DA
configuration and workflow corrections.

They do not establish:

- Bitwise reproducibility with cb-WoFS.
- Independent forecast skill improvement against observations.
- Attribution of the improvements to an individual DA change.
- Nonzero assimilation of every selected observation type.
- Scientific validation across all WoFS domains and cases.
- Full real-time operational readiness.

Automatic real-time observation selection remains
outside the scope of this implementation.

## 9. Retained evaluation evidence

The original Ursa experiment retains the detailed
atmospheric-field comparison results under:

    validation/G4_atmospheric_fields/summary/

Principal reports:

- G4_scientific_summary.txt
- G4_ensemble_summary.csv

The scientific experiments were completed before the
final launcher compatibility and documentation cleanup.
The final launcher dry run is a separate software
integration check.

## 10. Final release dry-run validation

The integrated release branch successfully completed an
isolated three-cycle acceptance dry run on NOAA Ursa
on January 2, 2027.

| Validation item | Result |
|---|---|
| Dependency protection | PASS |
| Restart protection | PASS |
| IC/BC input availability | PASS |
| Selected observation preflight | PASS |
| Runtime configuration rebasing | PASS |
| Original configuration checksum | PASS |
| BACKGROUND_PREP commands | 3 |
| GSI_OBSERVER commands | 3 |
| ENKF commands | 3 |
| WRF_CYCLING commands | 2 |
| Total planned submissions | 11 |
| Actual Slurm submissions | 0 |

All three requested analysis cycles passed observation
preflight using the original RUN240 observation inputs.

The final cycle was analysis-only because DA_ADVANCE_LAST
was set to NO.

The acceptance launcher correctly permitted unselected
radial velocity observations to be absent and required
PREPBUFR only at 1515 UTC.

The generated runtime configuration pointed to the new
release checkout. The original RUN240 runtime configuration
remained unchanged.

This dry run validates observation preflight, configuration
isolation, and workflow dependency construction. It does
not constitute a new computational GSI/EnKF experiment.

The dry-run GSI Observer resource configuration requested
two MPI tasks and two OpenMP threads per member.
This differs from the 24 MPI tasks documented for earlier
scientific validation. Resource equivalence and performance
have not been established by this dry run.

No computational resource defaults were changed during
the final launcher compatibility cleanup.

Clean-checkout executable and FIX provisioning, computational
resource validation, and real-time operational acceptance
remain separate validation activities.
