"""Check the dedicated POST prefix and the baseline versions."""
import importlib
from importlib.metadata import distribution
import json
import os
import platform
from pathlib import Path
import subprocess
import sys

home = Path(os.environ["HOMEwofs"]).resolve()
prefix = home / "python_env_post"


def requirements(name):
    """Return the package lines of a requirements file in sorc/."""
    lines = (home / "sorc" / name).read_text().splitlines()
    return [line.strip() for line in lines if line.strip() and not line.startswith("#")]


pip_versions = dict(line.split("==") for line in requirements("requirements_post_pip.txt"))
nssl_commits = {line.split(" @ ")[0]: line.rsplit("@", 1)[1]
                for line in requirements("requirements_post_nssl_packages.txt")}

if prefix.is_symlink() or Path(sys.prefix).resolve() != prefix:
    raise SystemExit(f"Wrong Python prefix {sys.prefix}")
if platform.python_version() != os.environ["post_python_ver"]:
    raise SystemExit(platform.python_version())
versions = dict(numpy="1.22.4", scipy="1.13.1", netCDF4="1.6.2", yaml="5.4.1",
                xarray="0.21.1", matplotlib="3.4.3", cartopy="0.21.1")
for name, version in versions.items():
    mod = importlib.import_module(name)
    if not Path(mod.__file__).resolve().is_relative_to(prefix) or mod.__version__ != version:
        raise SystemExit(f"Unexpected {name} {mod.__version__} {mod.__file__}")
    print(name, version)
for package, expected in {
    **pip_versions,
    "Pint": "0.19", "MetPy": "0.12.2",
    "Shapely": "2.0.1", "geopandas": "0.13.2",
    "pandas": "1.5.3",
    "scikit-image": "0.20.0",
    "scikit-learn": "1.7.2",
    "numba": "0.67.0",
    "llvmlite": "0.49.0",
    "pykdtree": "1.4.3",
    "pyresample": "1.26.1",
    "SHARPpy": "1.4.0",
}.items():
    actual = distribution(package).version
    if actual != expected:
        raise SystemExit(f"{package} expected {expected}, got {actual}")
for name in ("sklearn", "numba", "cv2", "numba_kdtree", "pysolar",
             "pint", "metpy", "metpy.calc", "shapely", "geopandas", "monte_python",
             "pykdtree.kdtree", "pyresample.kd_tree",
             "sharppy.sharptab.thermo", "sharppy.sharptab.winds",
             "sharppy.sharptab.utils", "sharppy.sharptab.profile"):
    mod = importlib.import_module(name)
    if not Path(mod.__file__).resolve().is_relative_to(prefix):
        raise SystemExit(f"Unexpected {name} location {mod.__file__}")
    print(name, mod.__file__)
for module, symbol in (("pyresample.kd_tree", "resample_nearest"),):
    if not callable(getattr(importlib.import_module(module), symbol, None)):
        raise SystemExit(f"Missing function {module}.{symbol}")
print("POST_DIAGNOSTIC_IMPORTS_PASS")
for package, expected in nssl_commits.items():
    dist = distribution(package)
    commit = json.loads(dist.read_text("direct_url.json") or "{}").get("vcs_info", {}).get("commit_id")
    if commit != expected:
        raise SystemExit(f"Unexpected {package} commit {commit}")
    print("POST_NSSL_PACKAGE_PASS", package, dist.version, commit)
out = subprocess.check_output([str(prefix/"bin/ncks"), "--version"],
                              stderr=subprocess.STDOUT, text=True)
if "5.1.5" not in out:
    raise SystemExit(out)
# The plots are saved uncompressed, with only a warning, if pngquant is missing.
if not os.access(prefix/"bin/pngquant", os.X_OK):
    raise SystemExit("pngquant is missing from the POST environment")
print("POST_PYTHON_PASS", sys.executable)
