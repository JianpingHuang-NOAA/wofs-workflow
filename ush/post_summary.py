"""WoFS ensemble summary and explicit publication."""
import json
import os
import sys
import tempfile
from pathlib import Path
from datetime import datetime, timedelta


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def leads(n):
    return range(12*n + int(n > 0), 12*(n+1)+1)


def valid(t):
    return start + timedelta(minutes=5*t)


def names(n):
    return {f"wofs_ALL_{t:02d}_{cycle[:8]}_{cycle[8:]}_{valid(t):%H%M}.nc"
            for t in leads(n)}


def prepare():
    import yaml
    from check_wrf_state import Dataset, read_times
    fcst = Path(os.environ["FCST_COM_DIR"]).resolve()
    folder = fcst / cycle
    members = [f"mem{i:02d}" for i in range(1, 19)]
    import re
    found = sorted(p.name for p in folder.iterdir()
                   if p.is_dir() and re.fullmatch(r'(mem|ENS_MEM_)\d+', p.name, re.I))
    require(found == members, ("Expected exactly mem01 through mem18", found))
    agg = json.loads((folder/"forecast_complete.json").read_text())
    rows = agg["members"]
    require(agg["status"] == "FORECAST_COMPLETE" and len(rows) in (18, 36), folder)
    times = {f"wrfwof_d01_{valid(t):%Y-%m-%d_%H:%M:%S}": valid(t) for t in leads(k)}
    for t in (0, hours*12):
        if t in leads(k):
            times[f"wrfout_d01_{valid(t):%Y-%m-%d_%H:%M:%S}"] = valid(t)
    for i, member in enumerate(members, 1):
        d = folder/member
        row = json.loads((d/"forecast_member.json").read_text())
        require(row == rows[i-1] and row["member"] == i and
                row["status"] == "FORECAST_MEMBER_COMPLETE" and
                row["initialization"] == cycle and
                row["end"] == valid(hours*12).strftime("%Y%m%d%H%M"), d)
        require(len(set(row["files"])) == len(row["files"]), d)
        for name, dt in times.items():
            path = d/name
            require(name in row["files"] and path.is_file() and path.stat().st_size, path)
            with Dataset(str(path)) as ds:
                require(read_times(ds) == [dt], path)
    cfg = yaml.safe_load((root/"template.yaml").read_text())
    cfg.update(rundate=cycle[:8], date_ext="", out_suffix="", process_times=[cycle[8:]],
               nt=hours*12, dt=5, ninit=1, nproc=min(len(leads(k)), int(os.getenv("SLURM_CPUS_PER_TASK","16"))), post_mode="after",
               member_prefix="mem", file_prefix="wrfwof_d01",
               fcstpath=str(fcst/"{init:%Y%m%d%H%M}")+"/", postpath=str(task/"POST")+"/")
    require("summary" in cfg["steps"], cfg)
    cfg["steps"] = {s: s == "summary" for s in cfg["steps"]}
    (task/"run_config.yaml").write_text(yaml.safe_dump(cfg, sort_keys=False))
    print("POST_INPUT_PASS", cycle, k, len(times)*18, "workers", cfg["nproc"])


def adapt(source, n):
    target = "for t in times if overwrite or not exists(join(outdir, all_files[t]))]"
    require(source.count(target) == 1, "Unexpected POST summary driver")
    span = leads(n)
    return source.replace(target, target.replace("in times ", f"in times[{span.start}:{span.stop}] "))


def run():
    from wofs.post import cape
    install = Path(os.environ["POST_INSTALL"])
    require(Path(cape.__file__).resolve().is_relative_to(install), cape.__file__)
    driver = install/"wofs/scripts/run_post.py"
    code = compile(adapt(driver.read_text(), k), str(driver), "exec")
    sys.argv = [str(driver), str(task/"run_config.yaml"), "--steps", "summary"]
    # Keep multiprocessing worker functions visible in __main__ on Ursa (Linux fork).
    globals().update(__file__=str(driver), __package__="wofs.scripts")
    exec(code, globals())


def inventory(n):
    from netCDF4 import Dataset
    d = root/f"hour{n}"/rel
    actual = {p.name for p in d.glob("wofs_ALL_*.nc")}
    require(actual == names(n), (n, actual ^ names(n)))
    for name in sorted(actual):
        with Dataset(str(d/name)) as ds:
            require([len(ds.dimensions[x]) for x in ("ne","lat","lon")] == [18,300,300]
                    and ds.variables, name)
        yield d/name


def finalize():
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        dest = Path(tmp)/rel
        dest.mkdir(parents=True)
        count = 0
        for n in range(hours):
            require((root/f"hour{n}/HOUR_SUCCESS").read_text().strip() == cycle, n)
            for path in inventory(n):
                os.link(path, dest/path.name)
                count += 1
        require(count == 12*hours+1, count)
        (Path(tmp)/"POST/INVENTORY_SUCCESS").write_text(f"{cycle} {count}\n")
        (Path(tmp)/"POST").rename(root/"POST")
    print("POST_HOURLY_INVENTORY_PASS", cycle, count, root/rel)


def compare():
    import numpy as np
    from netCDF4 import Dataset
    ref = Path(os.environ["POST_REFERENCE"])
    out = root/rel
    require(ref.resolve() != out.resolve(), ref)
    expected = set().union(*(names(n) for n in range(hours)))
    for d in (ref, out):
        require({p.name for p in d.glob("wofs_ALL_*.nc")} == expected, d)
    differences = []
    count = 0
    for name in sorted(expected):
        with Dataset(str(ref/name)) as a, Dataset(str(out/name)) as b:
            require(set(a.variables) == set(b.variables) and not a.groups and not b.groups, name)
            require({x: len(y) for x,y in a.dimensions.items()} ==
                    {x: len(y) for x,y in b.dimensions.items()}, name)
            for key, x in a.variables.items():
                y = b[key]
                require((x.dimensions,x.dtype) == (y.dimensions,y.dtype), (name,key))
                v,w = np.ma.asarray(x[...]), np.ma.asarray(y[...])
                numeric = v.dtype.kind in "fc"
                if not (np.array_equal(np.ma.getmaskarray(v),np.ma.getmaskarray(w))
                        and np.array_equal(v.filled(0),w.filled(0),equal_nan=numeric)):
                    differences.append((name,key))
                count += 1
    report = dict(files=len(expected), variables=count, differences=differences)
    (root/"comparison.json").write_text(json.dumps(report, indent=2))
    require(not differences, differences[:10])
    print("POST_VALUES_PASS", cycle, len(expected), count)


def publish():
    import hashlib
    import shutil
    from netCDF4 import Dataset

    def digest(path):
        h = hashlib.sha256()
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(8 << 20), b""):
                h.update(block)
        return h.hexdigest()

    src = root/rel
    expected = set().union(*(names(n) for n in range(hours)))
    require((root/"POST/INVENTORY_SUCCESS").read_text().split() ==
            [cycle, str(len(expected))], "Invalid inventory receipt")
    require({p.name for p in src.glob("wofs_ALL_*.nc")} == expected, src)
    report = root/"comparison.json"
    checked = None
    if report.exists():
        checked = json.loads(report.read_text())
        require(checked["files"] == len(expected) and checked["variables"] > 0
                and checked["differences"] == [], report)
    if os.getenv("POST_REQUIRE_COMPARE") == "YES":
        require(checked is not None, report)
    base = Path(os.environ["POST_COM_DIR"])
    require(base.is_absolute(), base)
    dst = base/Path(*rel.parts[1:])
    dst.parent.mkdir(parents=True, exist_ok=True)
    if os.path.lexists(dst):
        raise FileExistsError(dst)
    with tempfile.TemporaryDirectory(dir=dst.parent, prefix=".publish-") as stage:
        tmp = Path(stage)/dst.name
        tmp.mkdir()
        hashes = {}
        for name in sorted(expected):
            source, target = src/name, tmp/name
            require(source.is_file() and not source.is_symlink(), source)
            hashes[name] = digest(source)
            shutil.copyfile(source, target)
            require(digest(target) == hashes[name], target)
            with Dataset(str(target)) as ds:
                require([len(ds.dimensions[x]) for x in ("ne","lat","lon")] ==
                        [18,300,300] and ds.variables, name)
        pin = Path(os.environ["POST_INSTALL"], "POST_PIN").read_text().strip()
        receipt = dict(cycle=cycle, post_pin=pin, source=str(src), files=len(expected),
                       comparison=checked, sha256=hashes)
        (tmp/"summary_complete.json").write_text(json.dumps(receipt, indent=2)+"\n")
        if os.path.lexists(dst):
            raise FileExistsError(dst)
        tmp.rename(dst)
    print("POST_COM_PASS", cycle, len(expected), dst)


if __name__ == "__main__":
    phase, cycle, directory = sys.argv[1:]
    root = Path(directory).resolve()
    start = datetime.strptime(cycle,"%Y%m%d%H%M")
    require(start.minute in (0,30), cycle)
    hours = 3 if start.minute else 6
    rel = Path("POST")/cycle[:8]/"summary_files"/cycle[8:]
    if phase in ("prepare","check","run"):
        k = int(os.environ["SLURM_ARRAY_TASK_ID"])
        require(0 <= k < hours, k)
        task = root/f"hour{k}"
    if phase == "check":
        files = list(inventory(k))
        (task/"HOUR_SUCCESS").write_text(cycle+"\n")
        print("POST_HOUR_PASS", k, len(files))
    else:
        {"prepare":prepare, "run":run, "final":finalize, "compare":compare, "publish":publish}[phase]()
