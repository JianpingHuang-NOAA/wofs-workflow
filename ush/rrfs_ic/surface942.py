"""Opt-in experimental surface fields. No implicit units or wind height."""
from pathlib import Path
import os
import numpy as np
from netCDF4 import Dataset


def profile():
    mode = os.getenv("RRFS_RECORDS", "938")
    if mode not in ("938", "942"):
        raise ValueError("RRFS_RECORDS must be 938 or 942")
    if mode == "942":
        if os.getenv("RRFS_REFERENCE"):
            raise ValueError("Unset RRFS_REFERENCE for 942 records")
        if os.getenv("RRFS_SNOW_UNIT") not in ("m", "cm", "mm"):
            raise ValueError("Set RRFS_SNOW_UNIT only after checking snwdph units")
        if os.getenv("RRFS_WIND_ROOT"):
            if not Path(os.environ["RRFS_WIND_ROOT"]).is_absolute():
                raise ValueError("RRFS_WIND_ROOT must be absolute")
        elif os.getenv("RRFS_WIND_SOURCE") != "verified_10m_earth_ms":
            raise ValueError("Supply RRFS_WIND_ROOT or verify restart winds as 10 m earth-relative m/s")
    return int(mode)


def prmsl_trial(ps, terrain, t2m, q2m):
    """Experimental hypsometric reduction using an isothermal virtual column."""
    if not np.all((t2m>140)&(t2m<380)&(q2m>=0)&(q2m<0.1)):
        raise ValueError("Invalid temperature K or specific humidity kg/kg")
    tv=t2m*(1+(461.5/287.05-1)*q2m)
    p=ps*np.exp(9.80665*terrain/(287.05*tv))
    if not np.all((p>60000)&(p<120000)):
        raise ValueError("Invalid trial PRMSL Pa")
    return p


def wind_path(cycle, member):
    return Path(os.environ["RRFS_WIND_ROOT"])/cycle/member/"wind10.nc"


def fields(r, ps, terrain):
    unit = os.environ["RRFS_SNOW_UNIT"]
    attr = str(getattr(r.vars["snwdph"],"units","")).strip().lower()
    if attr not in ("","unknown",unit):
        raise ValueError(("Contradictory snow units",attr,unit))
    snow = r.read("snwdph") * {"m":1., "cm":.01, "mm":.001}[unit]
    if np.any((snow<0)|(snow>50)):
        raise ValueError("Invalid snow depth in m")
    if os.getenv("RRFS_WIND_ROOT"):
        cycle = r.start.strftime("%Y%m%d%H")
        with Dataset(str(wind_path(cycle,r.key))) as ds:
            if (str(ds.cycle),ds.member,ds.lead_hours,ds.wind_reference)!=(cycle,r.key,1,"earth"):
                raise ValueError("Wind cycle/member/lead/reference mismatch")
            def read(name):
                x=ds[name][:]
                if x.shape!=r.shape or np.ma.is_masked(x) or not np.isfinite(x).all():
                    raise ValueError(name)
                return np.asarray(x,dtype=float)
            for key in ("geolat","geolon"):
                if not np.allclose(read(key),r.read(key),rtol=0,atol=1e-5):
                    raise ValueError("Wind grid mismatch")
            for key in ("u10","v10"):
                if ds[key].units!="m s-1" or ds[key].height_m!=10:
                    raise ValueError(key)
            u,v=read("u10"),read("v10")
    else:
        u,v=r.read("u_srf"),r.read("v_srf")
    if np.max(np.hypot(u,v))>200:
        raise ValueError("Invalid 10 m wind")
    return prmsl_trial(ps,terrain,r.read("t2m"),r.read("q2m")),snow,u,v
