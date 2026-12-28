#!/usr/bin/env python3
"""Validate and publish forecast files atomically per member; aggregate receipts."""
import os
import json
import fcntl
import shutil
import tempfile
from datetime import timedelta
from pathlib import Path
from netCDF4 import Dataset
from check_wrf_state import read_times
from read_da_runtime_config import parse_time

def main():
    e = os.environ
    root = Path(e["FORECAST_OUT"])
    root.mkdir(parents=True, exist_ok=True)
    member = int(e["MEMBER"])
    data = Path(e["DATA"])
    start, end = map(parse_time, (e["WRF_START_TIME"], e["WRF_END_TIME"]))
    files = sorted(p for p in data.iterdir() if p.name.startswith(("wrfout_d01_", "wrfwof_d01_", "wrfaux", "auxhist")) and p.is_file())
    if not files:
        raise ValueError("No forecast outputs")
    history_times = []
    wof_times = []
    for p in files:
        with Dataset(p) as ds:
            times = read_times(ds)
            if not times or min(times)<start or max(times)>end:
                raise ValueError(f"Invalid forecast times: {p}")
            if p.name.startswith("wrfwof_d01_"):
                if len(times) != 1:
                    raise ValueError(f"Expected one record: {p}")
                wof_times.extend(times)
            if p.name.startswith("wrfout_d01_"):
                if len(times) != 1:
                    raise ValueError(f"Expected one history record: {p}")
                history_times.extend(times)
    if sorted(history_times) != [start, end]:
        raise ValueError("Incomplete, duplicate, or unexpected WRF history output")
    expected = [start + timedelta(minutes=m) for m in range(
        0, int((end-start).total_seconds()//60)+1, 5)]
    if sorted(wof_times) != expected:
        raise ValueError("Incomplete or duplicate five-minute wrfwof output")
    target = root / f"mem{member:02d}"
    with tempfile.TemporaryDirectory(prefix=".stage-", dir=root) as temp:
        stage = Path(temp)/"member"
        stage.mkdir()
        for p in files:
            shutil.copy2(p, stage/p.name)
        for name in ("namelist.input", "forecast_vars_d01.txt", "runtime_sources.txt", "rsl.out.0000", "rsl.error.0000", "OUTPUT.wrf", "OUTPUT.update_wrf_bc"):
            if (data/name).is_file():
                shutil.copy2(data/name, stage/name)
        receipt = dict(status="FORECAST_MEMBER_COMPLETE", initialization=e["WRF_START_TIME"], end=e["WRF_END_TIME"], member=member, files=[p.name for p in files])
        (stage/"forecast_member.json").write_text(json.dumps(receipt, indent=2)+"\n")
        with (root/".publication.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if target.exists():
                raise FileExistsError(target)
            stage.rename(target)
            receipts=[]
            for m in range(1,int(e["FCST_SIZE"])+1):
                path=root/f"mem{m:02d}"/"forecast_member.json"
                if not path.is_file():
                    return
                r=json.loads(path.read_text())
                if (r["member"],r["initialization"],r["end"],r["status"])!=(m,receipt["initialization"],receipt["end"],receipt["status"]):
                    raise ValueError(f"Receipt mismatch: {path}")
                receipts.append(r)
            pending=root/".forecast_complete.tmp"
            pending.write_text(json.dumps(dict(status="FORECAST_COMPLETE", scientific_validation_complete=False, members=receipts),indent=2)+"\n")
            pending.replace(root/"forecast_complete.json")
if __name__=="__main__":
    main()
