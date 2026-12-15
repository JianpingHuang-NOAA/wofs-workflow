# WoFS FORECAST (development)

Derived from NSSL RUN_FCST00_RLT.csh and RUN_FCST30_RLT.csh.
One Slurm array per explicitly selected initialization; schedule is independent
of the shorter DA integration interval. Only :00 and :30 DA cycles after FCST_SPINUP_MINUTES
(default 120 minutes) are accepted.

For the 15Z WoFS initialization, the production forecast
window is 1700 UTC through 0300 UTC the following day.

List the forecast initialization times, end times and
durations with:

```bash
python ush/forecast_config.py "$CFG" --schedule
```
The controller does not wait for future DA cycles: submit after the EnKF analysis
and state receipts exist. Failed members can be resubmitted using a subset array.
Successful members are not overwritten.

## Scientific settings and prerequisites

* Hourly: 360 minutes; half-hourly: 180 minutes; primary history interval equals
  duration. FCST_MINUTES_00, FCST_MINUTES_30 are generated from domain YAML.
* Adaptive steps: start at ts, min 2 s, max 20 s, increase 5%, step to output.
* Precipitation reset and accumulation: 5 min where present in template.
* Hourly tasks: WRF_FCORES; half-hour: FCST_NTASKS_30 (72).
  Existing centralized forecast allocation otherwise applies. Verify against
  archived Slurm jobs before claiming legacy rank equivalence.
* The operational default uses 36 DA cycling members and
  18 free forecast members, consistent with CB-WoFS.
* FCST_SIZE selects the first members of ENS_SIZE.
  Forecast members 1 through 18 use their corresponding
  EnKF analyses, physics templates and REAL boundary conditions.
* An expanded 36-member forecast remains available by setting
  FCST_SIZE to 36 before generating the runtime configuration.
* Forecast ensemble selection does not change the DA ensemble size.
* No additive noise; private copies of analysis and boundary files.
* Require original forecast-specific namelists, forecast_vars_d01.txt and
  legacy forecast input.nml (not assumed equivalent to cycling input.nml).
* Require installed WRF executables, FIX tables and Python environment as in DA.

## Run on Ursa

Use a generated runtime configuration belonging to this checkout and pointing
to the intended DA and REAL products. For development only, explicitly authorize
analysis candidates. Supply absolute paths to the verified forecast resources.

```bash
export WRF_ALLOW_ANALYSIS_CANDIDATE=YES KEEPDATA=YES
export WRF_FORECAST_TEMPLATE_DIR=/path/to/namelists.WOFS.fcst
export WRF_FORECAST_VARS=/path/to/forecast_vars_d01.txt
export WRF_FORECAST_BC_NML=/path/to/input.nml
WRF_FORECAST_DEVELOPMENT=YES bash ush/run_wofs_forecast.sh "$CFG" 202611021530 1
```

15:30 is a controlled smoke-test initialization, not an archived forecast start
for the Nov 2 case. For actual historical comparison use 17:00 and 17:30 (after
their DA analysis or equivalent controlled input has been prepared).
Omit the final argument for all members, or use an explicit remaining array.

Outputs: FCST_COM_DIR/YYYYMMDDHHMM/memNN, including history and recognized
auxiliary NetCDF streams, logs and member receipt. A locked aggregate receipt
forecast_complete.json indicates all configured forecast members completed.
Scientific validation remains false. Verify auxiliary-stream naming, cadence,
variables, complete inventory and namelist equivalence against archived NSSL
outputs before operational acceptance. POST is out of scope.
