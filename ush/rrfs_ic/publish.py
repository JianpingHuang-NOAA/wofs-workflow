"""Stage a complete member on the destination filesystem, then rename it."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from integrate import assemble, expose


def main():
    env = os.environ
    parent = Path(env["COMOUT"])
    dest = parent / env["MEM"]
    valid = env["VALID"]
    products = [Path("parts") / ("GRIBFILE.AA" + c) for c in "ABCDE"]
    products.append(Path("Vtable"))
    with tempfile.TemporaryDirectory(dir=parent, prefix="." + dest.name + ".") as tmp:
        stage = Path(tmp) / "member"
        (stage / "parts").mkdir(parents=True)
        for src in products:
            if not src.is_file() or not src.stat().st_size:
                raise ValueError(src)
            if env.get("KEEPDATA", "NO") == "NO" and src.stat().st_dev == stage.stat().st_dev:
                os.link(src, stage / src)
            else:
                shutil.copyfile(src, stage / src)
        with (stage / "SHA256SUMS").open("w") as stream:
            subprocess.run(["sha256sum", *products], cwd=stage, stdout=stream, check=True)
        if env.get("RRFS_PACKING")=="c3_trial":
            shutil.copyfile("packing_errors.csv",stage/"packing_errors.csv")
            shutil.copyfile(Path(env["HOMEwofs"])/"parm/ic_prep_rrfs/grib2_packing.yaml",stage/"grib2_packing.yaml")
        assemble(stage, int(dest.name[1:]))
        if env.get("RRFS_RECORDS") == "940":
            (stage/"SURFACE_TRIAL.txt").write_text(
                f"940 records. Experimental {env['RRFS_WIND_SOURCE']} winds; earth-relative assumption unverified.\n"
                f"F10M: {env['RRFS_F10M_ROOT']}/{env['MEM']}/f10m.nc\n")
        if env.get("RRFS_RECORDS") == "942":
            (stage/"SURFACE_TRIAL.txt").write_text(
                "942 records. Experimental PRMSL, isothermal 2 m virtual temperature.\n"
                f"Snow input {env['RRFS_SNOW_UNIT']}. Winds {env.get('RRFS_WIND_ROOT') or 'operator-confirmed restart'}.\n")
        (stage / "IC_PREP_RRFS_SUCCESS").write_text(
            f"{env['INIT_TIME']} F01 {valid} {dest.name} technical validation only\n")
        if dest.exists() or dest.is_symlink():
            raise FileExistsError(dest)
        stage.rename(dest)
        expose(dest, int(dest.name[1:]))


if __name__ == "__main__":
    main()
