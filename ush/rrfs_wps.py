"""Opt-in RRFSDAS IC adapter. BC always uses the original settings."""
import os
from pathlib import Path
import subprocess


def selected(stage, member=None):
    if stage != "IC":
        return False
    source = os.getenv("WPS_IC_SOURCE", "HRRRDAS")
    if source not in {"HRRRDAS", "RRFSDAS"}:
        raise ValueError(source)
    if source == "HRRRDAS":
        return False
    if member is not None and not 1 <= member <= 30:
        raise ValueError("RRFSDAS member outside 1..30")
    return True


def inputs(args, start, end, vtable):
    if start != end or start.strftime("%Y%m%d%H") != args.cdate or start.hour != 15 or start.minute or start.second:
        raise ValueError("Expected one 15 UTC analysis")
    single = os.getenv("RRFS_SINGLE_GRIB")
    if single:
        path = Path(single)
        name = f"wrfnat_rrfsdas_newse_mem{args.member:04d}_01.grib2"
        if not path.is_absolute() or path.name != name or not path.is_file():
            raise ValueError(f"Expected absolute path to {name}")
        if not 0 < path.stat().st_size < 2**31:
            raise ValueError("Single-file trial requires a file below 2 GiB")
        if (path.parent / "Vtable").read_bytes() != vtable.read_bytes():
            raise ValueError("Packing trial Vtable mismatch")
        manifest = path.parent / (name + ".sha256")
        tokens = manifest.read_text().split()
        if len(tokens) != 2 or tokens[1] != name:
            raise ValueError("Unexpected single-file manifest")
        subprocess.run(["sha256sum", "--quiet", "-c", manifest.name],
                       cwd=path.parent, check=True)
        print("RRFSDAS single input", path)
        return [path]
    root = Path(os.environ["RRFS_IC_DIR"])
    if not root.is_absolute():
        raise ValueError(root)
    member = f"m{args.member:03d}"
    folder = root / member
    marker = (folder / "IC_PREP_RRFS_SUCCESS").read_text().split()
    if marker[:4] != [start.strftime("%Y%m%d14"), "F01", start.strftime("%Y-%m-%d_%H"), member]:
        raise ValueError(f"Wrong cycle or member in {folder}")
    parts = [folder / "parts" / ("GRIBFILE.AA" + c) for c in "ABCDE"]
    if set((folder / "parts").iterdir()) != set(parts):
        raise ValueError("Expected exactly five parts")
    if any(not 0 < p.stat().st_size < 2**31 for p in parts):
        raise ValueError("Invalid GRIB2 part size")
    if (folder / "Vtable").read_bytes() != vtable.read_bytes():
        raise ValueError("Vtable differs from IC_PREP_RRFS")
    names = [row.split("  ", 1)[1] for row in (folder / "SHA256SUMS").read_text().splitlines()]
    if sorted(names) != sorted(["Vtable"] + [str(p.relative_to(folder)) for p in parts]):
        raise ValueError("Unexpected IC manifest")
    subprocess.run(["sha256sum", "--quiet", "-c", "SHA256SUMS"], cwd=folder, check=True)
    return parts


def validate_columns(nc, top_pa=None):
    """Check physical profiles after horizontal interpolation, excluding surface slot 0."""
    import numpy as np
    for name in "PRES GHT TT UU VV SPECHUMD QC QR QI QS QG QNC QNI QNR".split():
        var = nc.variables[name]
        if var.dimensions[:2] != ("Time", "num_metgrid_levels") or var.shape[:2] != (1, 66):
            raise ValueError((name, var.dimensions, var.shape))
    prev_p = prev_h = None
    for k in range(1, 66):
        p = nc["PRES"][0, k]
        h = nc["GHT"][0, k]
        for x in (p, h):
            if np.ma.is_masked(x) or not np.isfinite(x).all() or np.any(abs(x) > 1e10):
                raise ValueError(f"Missing pressure or height at {k}")
        if np.any(p <= 0) or np.any(p > 120000):
            raise ValueError(f"Pressure outside Pa range at {k}")
        if prev_p is not None and (np.any(p >= prev_p) or np.any(h <= prev_h)):
            raise ValueError(f"Nonmonotone pressure/height at level {k}")
        prev_p, prev_h = p, h
    print("Maximum pressure at highest input mass level (Pa)", float(p.max()))
    if top_pa is not None and np.any(p > top_pa):
        raise ValueError(f"Insufficient upper coverage for {top_pa} Pa")
    print("RRFS_PROFILE_PASS")


def inventory(path):
    import collections
    import struct
    expected = path.name.split(":")[-1].encode()
    counts=collections.Counter()
    levels=collections.defaultdict(list)
    with open(path,'rb') as f:
        def record(skip=False):
            b=f.read(4)
            if not b: return None
            n=struct.unpack('>I',b)[0]
            if skip: f.seek(n,1); data=n
            else: data=f.read(n)
            if f.read(4)!=b: raise ValueError('invalid record boundary')
            return data
        while True:
            v=record()
            if v is None: break
            if v!=struct.pack('>i',5): raise ValueError('expected big endian WPS format v5')
            date,lead,src,field,units,desc,z,nx,ny,proj=struct.unpack('>24sf32s9s25s46sfiii',record())
            if not date.startswith(expected) or proj!=0: raise ValueError((date,proj))
            if (nx,ny)!=(2481,1201):
                raise ValueError((nx,ny))
            record(); record()
            if record(True)!=nx*ny*4: raise ValueError('bad grid length')
            counts[field.decode().strip()]+=1
            levels[field.decode().strip()].append(z)
    print('Intermediate counts',dict(sorted(counts.items())))
    errors=[]
    # WPS stores surface winds in slot 200100 along with surface TT.
    # Preserve 938 behavior and require a complete pair in the 940 trial.
    profile = os.getenv("RRFS_RECORDS", "")
    pair = tuple(levels[key].count(200100) for key in ("UU", "VV"))
    allowed = {"938": {(0, 0)}, "940": {(1, 1)}}.get(profile, {(0, 0), (1, 1)})
    if pair not in allowed:
        errors.append(("surface UU/VV counts", pair, "profile", profile))
    for key in ("UU", "VV"):
        levels[key] = [z for z in levels[key] if z != 200100]
    for key in 'HGT PRESSURE TT SPECHUMD UU VV QC QR QI QS QG QNC QNI QNR'.split():
        vals=levels[key]
        if key in ('TT','SPECHUMD'): vals=[v for v in vals if v!=200100]
        if sorted(vals)!=list(range(1,66)):
            errors.append((key,'missing',sorted(set(range(1,66))-set(vals)),'count',len(vals)))
    for prefix in ['SOILT','SOILM']:
        for cm in [0,1,4,10,30,60,100,160,300]:
            key=prefix+('%03d'%cm)
            if counts[key]!=1: errors.append((key,counts[key]))
    if errors: raise ValueError(errors)
    print('SPLIT_UNGRIB_PASS 14 x 65 atmospheric levels plus 18 soil fields')



if __name__ == "__main__":
    import sys
    mode, manifest = sys.argv[1:]
    rows = Path(manifest).read_text().splitlines()
    if len(rows) != 1:
        raise ValueError("Expected one valid time")
    if mode == "inventory":
        inventory(Path(rows[0]))
    elif mode == "profiles":
        from netCDF4 import Dataset
        with Dataset(rows[0]) as dataset:
            validate_columns(dataset)
    else:
        raise ValueError(mode)
