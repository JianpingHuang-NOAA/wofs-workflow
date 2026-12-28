import sys
import tempfile
import types
from pathlib import Path
from datetime import datetime
from unittest.mock import patch
import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"ush"))
import post_summary as p


class Fixture:
    def __init__(self, path):
        self.groups = {}
        self.dimensions = dict(ne=range(18),lat=range(300),lon=range(300))
        self.variables = {"field":self}
        self.dtype = np.dtype(float)
        self.value = float(Path(path).read_text())

    def __getitem__(self, key):
        return self if isinstance(key,str) else np.array([self.value])

    def __enter__(self):
        return self

    def __exit__(self,*args):
        pass


with patch.dict(sys.modules,netCDF4=types.SimpleNamespace(Dataset=Fixture)):
    for c,h in [("202611021800",6),("202611021830",3)]:
        with tempfile.TemporaryDirectory() as d:
            p.root = Path(d)
            p.hours, p.cycle, p.start = h,c,datetime.strptime(c,"%Y%m%d%H%M")
            p.rel = Path("POST")/c[:8]/"summary_files"/c[8:]
            covered = []
            ref = p.root/"reference"
            ref.mkdir()
            for n in range(h):
                source = "tasks=[t for t in times if overwrite or not exists(join(outdir, all_files[t]))]"
                scope = dict(times=list(range(h*12+1)),overwrite=True)
                exec(p.adapt(source,n),scope)
                covered.extend(scope["tasks"])
                folder = p.root/f"hour{n}"
                (folder/p.rel).mkdir(parents=True)
                (folder/"HOUR_SUCCESS").write_text(c)
                for name in p.names(n):
                    (folder/p.rel/name).write_text("1")
                    (ref/name).write_text("1")
            assert covered == list(range(12*h+1))
            p.finalize()
            with patch.dict(p.os.environ,POST_REFERENCE=str(ref)):
                p.compare()
                with patch.dict(p.os.environ,POST_COM_DIR=str(p.root/"com"),POST_INSTALL=str(p.root)):
                    (p.root/"POST_PIN").write_text("test-pin\n")
                    p.publish()
                    dst = p.root/"com"/Path(*p.rel.parts[1:])
                    assert not (dst/name).samefile(p.root/p.rel/name)
                    assert len(list(dst.glob("*.nc"))) == h*12+1
                    try:
                        p.publish()
                    except FileExistsError:
                        pass
                    else:
                        raise AssertionError("duplicate accepted")
                (ref/name).write_text("2")
                try:
                    p.compare()
                except ValueError:
                    pass
                else:
                    raise AssertionError("changed field accepted")
print("SUMMARY_FIXTURE_PASS")
