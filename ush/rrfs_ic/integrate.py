"""Assemble F01 GRIB2 without changing the split WPS manifest."""
import hashlib
import os
from pathlib import Path
import sys
import tempfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def assemble(folder, member):
    if not 1 <= member <= 30:
        raise ValueError(member)
    name = f"wrfnat_rrfsdas_newse_mem{member:04d}_01.grib2"
    dest = folder / name
    side = folder / (name + ".sha256")
    manifest = dict()
    for row in (folder / "SHA256SUMS").read_text().splitlines():
        sha, key = row.split("  ", 1)
        if key in manifest:
            raise ValueError(key)
        manifest[key] = sha
    if digest(folder / "Vtable") != manifest["Vtable"]:
        raise ValueError("Vtable checksum mismatch")
    total = hashlib.sha256()
    count = 0
    with tempfile.TemporaryDirectory(dir=folder, prefix=".join-") as tmp:
        out = Path(tmp) / name
        with out.open("wb") as target:
            for suffix, expected in zip("ABCDE", (210,182,182,182,182)):
                key = "parts/GRIBFILE.AA" + suffix
                part = hashlib.sha256()
                n = 0
                with (folder / key).open("rb") as src:
                    while header := src.read(16):
                        if len(header) != 16 or header[:4] != b"GRIB" or header[7] != 2:
                            raise ValueError(f"Bad GRIB2 header in {key}")
                        size = int.from_bytes(header[8:], "big")
                        if not 20 <= size <= 2**31-1:
                            raise ValueError(size)
                        data = src.read(size-16)
                        if len(data) != size-16 or not data.endswith(b"7777"):
                            raise ValueError(f"Truncated GRIB2 in {key}")
                        for block in (header, data):
                            target.write(block)
                            part.update(block)
                            total.update(block)
                        n += 1
                if n not in ((210,212,214) if suffix=="A" else (expected,)) or part.hexdigest() != manifest[key]:
                    raise ValueError(f"Check count or checksum for {key}, got {n}")
                count += n
        sha = total.hexdigest()
        if digest(out) != sha:
            raise ValueError("Output readback mismatch")
        check = Path(tmp) / side.name
        check.write_text(f"{sha}  {name}\n")
        if side.exists() and side.read_bytes() != check.read_bytes():
            raise ValueError(side)
        if dest.exists():
            if digest(dest) != sha:
                raise FileExistsError(dest)
        else:
            os.link(out, dest)
        if not side.exists():
            os.link(check, side)
    print("INTEGRATED_GRIB2_PASS", name, count, dest.stat().st_size)


def expose(folder, member):
    src = folder / f"wrfnat_rrfsdas_newse_mem{member:04d}_01.grib2"
    dest = folder.parent / "ModifyRRFSDASWorkflowTask" / f"mem{member:02d}" / src.name
    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.link(src, dest)
    except FileExistsError:
        if not src.samefile(dest):
            raise
    print("RRFS_MEMBER_FILE_PASS", dest)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    member = int(sys.argv[2])
    cycle = sys.argv[3]
    expected = [cycle[:8]+"14", "F01", f"{cycle[:4]}-{cycle[4:6]}-{cycle[6:8]}_15", f"m{member:03d}"]
    if cycle[8:] != "15" or (folder/"IC_PREP_RRFS_SUCCESS").read_text().split()[:4] != expected:
        raise ValueError("Member or cycle mismatch")
    assemble(folder, member)
    expose(folder, member)
