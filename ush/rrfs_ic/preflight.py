"""Check the Ursa pilot runtime and input inventory without scanning field arrays."""
import os
from datetime import datetime
from pathlib import Path
import sys
import re
import yaml
import scipy.spatial
import netCDF4
import eccodes
from surface942 import profile, wind_path, f10m_path


def main():
    env = os.environ
    valid = env["CDATE"]
    if datetime.strptime(valid, "%Y%m%d%H").strftime("%Y%m%d15") != valid:
        raise ValueError("Expected WoFS YYYYMMDD15")
    for key in ("RRFS_ROOT", "COMOUT", "DATAROOT", "HOMEwofs", "WOFS_PYTHON"):
        if not Path(env[key]).is_absolute():
            raise ValueError(f"Expected absolute path for {key}")
    handle = eccodes.codes_grib_new_from_samples("regular_ll_sfc_grib2")
    eccodes.codes_release(handle)
    parm = Path(env["HOMEwofs"]) / "parm/wps"
    mode = profile()
    for name in (("tables/Vtable.WoFS.RRFSDAS" if mode==942 else "tables/Vtable.WoFS.ICs"),):
        if not (parm / name).is_file():
            raise FileNotFoundError(parm / name)
    day = valid[:8]
    case = Path(env["RRFS_ROOT"]) / f"enkfrrfs.{day}/14"
    cfg = yaml.safe_load((case / "fix/case.yaml").read_text())
    if (str(cfg["cycle"]), cfg["lead"], cfg["bounds"]) != (
            day + "14", 1, [1428, 3635, 123, 1600]):
        raise ValueError(f"Unexpected cycle, lead or grid in {case}")
    required = {"fix": {"coordinates.nc"}}
    suffixes = ("coupler.res", "fv_core.res.nc", "fv_core.res.tile1.nc",
                "fv_tracer.res.tile1.nc", "fv_srf_wnd.res.tile1.nc", "sfc_data.nc")
    for arg in sys.argv[1:]:
        if not arg.isdecimal() or not 1 <= int(arg) <= 30:
            raise ValueError(arg)
        member = f"m{int(arg):03d}"
        if mode == 940 and not f10m_path(case,member).is_file():
            raise FileNotFoundError(f10m_path(case,member))
        if mode == 942 and os.getenv("RRFS_WIND_ROOT"):
            path = wind_path(day+"14", member)
            if not path.is_file():
                raise FileNotFoundError(path)
        required[member] = {f"{day}.150000.{suffix}" for suffix in suffixes}
        required["extra/" + member] = {"numbers.nc"}
    for folder, expected in required.items():
        path = case / folder
        if yaml.safe_load((path / "case.yaml").read_text()) != cfg:
            raise ValueError(f"Inconsistent case in {path}")
        names = set()
        for line in (path / "SHA256SUMS").read_text().splitlines():
            sha, name = line.split("  ", 1)
            if not re.fullmatch("[0-9a-f]{64}", sha) or name in names:
                raise ValueError(line)
            names.add(name)
        if names != expected | {"case.yaml"}:
            raise ValueError(f"Unexpected manifest in {path}: {names}")
        for name in names:
            if not (path / name).is_file() or not (path / name).stat().st_size:
                raise FileNotFoundError(path / name)
    print("PREFLIGHT_PASS", case, sys.argv[1:], "ecCodes", eccodes.codes_get_api_version())


if __name__ == "__main__":
    main()
