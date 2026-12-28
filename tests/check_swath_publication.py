#!/usr/bin/env python3
"""Synthetic acceptance tests for WoFS swath publication."""

import contextlib
import fcntl
import importlib.util
import io
import json
import os
import shutil
import tempfile

from pathlib import Path
from unittest.mock import patch

from netCDF4 import Dataset


HOME = Path(__file__).resolve().parents[1]

spec = importlib.util.spec_from_file_location(
    "post_swath",
    HOME / "ush/post_swath.py",
)

sw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sw)

CYCLE = "202611021930"

REL = Path("20261102/summary_files/1930")

PRODUCTS = ("SWT", "30M", "60M")

ALL_NAMES = sw.product_names(CYCLE, "ALL")

SWATH_NAMES = set().union(*[
    sw.product_names(CYCLE, p)
    for p in PRODUCTS
])

GRID = {"xlat", "xlon", "hgt"}

assert len(ALL_NAMES) == 37
assert len(SWATH_NAMES) == 71


def write_json(path, data):
    path.write_text(
        json.dumps(data, indent=2) + "\n"
    )


def make_nc(path, initial):
    dims = (
        ("ne", "lat", "lon")
        if initial
        else ("NE", "NY", "NX")
    )

    with Dataset(path, "w", format="NETCDF4") as ds:

        for name, size in zip(dims, (18, 300, 300)):
            ds.createDimension(name, size)

        for name in ("NY", "NX"):
            if name not in ds.dimensions:
                ds.createDimension(name, 300)

        for name in sorted(sw.SWATH_VARIABLES):

            vdims = (
                ("NY", "NX")
                if name in GRID
                else dims
            )

            v = ds.createVariable(
                name,
                "f4",
                vdims,
                zlib=True,
                complevel=1,
            )

            v[:] = 1.0


def snapshot(directory, names):
    return {
        name: sw.digest(directory / name)
        for name in sorted(names)
    }


def fixture(parent, label, templates):

    case = parent / label

    com = case / "COM"
    dest = com / REL

    run = case / "RUN"
    source = run / "POST" / REL

    dest.mkdir(parents=True)
    source.mkdir(parents=True)

    for name in sorted(ALL_NAMES):
        shutil.copyfile(
            templates / "initial.nc",
            dest / name,
        )

        (source / name).symlink_to(dest / name)

    summary_hashes = snapshot(dest, ALL_NAMES)

    write_json(
        dest / "summary_complete.json",
        {
            "cycle": CYCLE,
            "post_pin": "test-pin",
            "source": str(case / "SUMMARY"),
            "files": len(ALL_NAMES),
            "comparison": None,
            "sha256": summary_hashes,
        },
    )

    for name in sorted(SWATH_NAMES):

        initial = name.startswith("wofs_SWT_00_")

        template = (
            "initial.nc" if initial else "later.nc"
        )

        shutil.copyfile(
            templates / template,
            source / name,
        )

    write_json(
        run / "swath_inputs.json",
        {
            "cycle": CYCLE,
            "source": str(dest.resolve()),
            "summary_receipt_sha256": sw.digest(
                dest / "summary_complete.json"
            ),
            "summary_sha256": summary_hashes,
        },
    )

    write_json(
        run / "swath_inventory.json",
        {
            "cycle": CYCLE,
            "counts": {
                p: len(sw.product_names(CYCLE, p))
                for p in PRODUCTS
            },
            "files": len(SWATH_NAMES),
            "sha256": snapshot(source, SWATH_NAMES),
        },
    )

    return com, dest, run, source


def invoke(com, run):

    output = io.StringIO()

    (run / "POST_PIN").write_text("test-pin\n")

    with patch.dict(
        os.environ,
        {"POST_COM_DIR": str(com), "POST_INSTALL": str(run)},
    ):
        with contextlib.redirect_stdout(output):
            sw.publish(CYCLE, run)

    return output.getvalue()


def existing_swaths(dest):
    return {
        p.name
        for product in PRODUCTS
        for p in dest.glob(f"wofs_{product}_*.nc")
    }


def original_summary(dest):
    return snapshot(
        dest,
        ALL_NAMES | {"summary_complete.json"},
    )


def verify_complete(dest, run):

    receipt = json.loads(
        (dest / "swath_complete.json").read_text()
    )

    expected = json.loads(
        (run / "swath_inventory.json").read_text()
    )

    assert receipt["status"] == "PASS"
    assert receipt["cycle"] == CYCLE
    assert receipt["files"] == 71
    assert receipt["counts"] == expected["counts"]
    assert receipt["sha256"] == expected["sha256"]

    assert existing_swaths(dest) == SWATH_NAMES

    assert snapshot(dest, SWATH_NAMES) == \
        expected["sha256"]


def reject(com, run, expected_error):

    try:
        invoke(com, run)
    except (ValueError, RuntimeError, OSError) as exc:

        assert expected_error in str(exc), (
            expected_error,
            str(exc),
        )

        print("EXPECTED_REJECTION:", str(exc))

    else:
        raise AssertionError(
            "Publication unexpectedly succeeded"
        )


def main():

    work = Path(os.environ["POST_WORK"])

    assert work.is_absolute()
    assert work.is_dir()

    with tempfile.TemporaryDirectory(
        prefix="swath_publication_fixture.",
        dir=work,
    ) as directory:

        parent = Path(directory)

        print("FIXTURE_ROOT:", parent)

        templates = parent / "templates"
        templates.mkdir()

        make_nc(templates / "initial.nc", True)
        make_nc(templates / "later.nc", False)

        first = sorted(SWATH_NAMES)[0]
        first_all = sorted(ALL_NAMES)[0]

        # T01: Normal publication.
        com, dest, run, source = fixture(
            parent, "T01", templates
        )

        original = original_summary(dest)

        log = invoke(com, run)

        assert (
            f"POST_SWATH_PUBLICATION_FILES_PASS "
            f"{CYCLE} 71 0"
        ) in log

        verify_complete(dest, run)

        assert original_summary(dest) == original

        print("T01_NORMAL_PUBLICATION_PASS")

        # T02: Completed publication is a no-op.
        marker = dest / "swath_complete.json"

        before = snapshot(
            dest,
            SWATH_NAMES | {"swath_complete.json"},
        )

        inode = marker.stat().st_ino
        mtime = marker.stat().st_mtime_ns

        log = invoke(com, run)

        assert "POST_SWATH_PUBLICATION_NOOP_PASS" in log

        assert snapshot(dest, set(before)) == before

        assert marker.stat().st_ino == inode
        assert marker.stat().st_mtime_ns == mtime
        assert original_summary(dest) == original

        print("T02_REPEATED_PUBLICATION_PASS")

        # T03: Resume an incomplete publication.
        com, dest, run, source = fixture(
            parent, "T03", templates
        )

        original = original_summary(dest)

        partial = sorted(SWATH_NAMES)[:20]

        for name in partial:
            shutil.copyfile(
                source / name,
                dest / name,
            )

        inodes = {
            name: (dest / name).stat().st_ino
            for name in partial
        }

        log = invoke(com, run)

        assert (
            f"POST_SWATH_PUBLICATION_FILES_PASS "
            f"{CYCLE} 51 20"
        ) in log

        verify_complete(dest, run)

        assert original_summary(dest) == original

        for name in partial:
            assert (dest / name).stat().st_ino == \
                inodes[name]

        print("T03_PARTIAL_PUBLICATION_RESTART_PASS")

        # T04: Reject a conflicting destination.
        com, dest, run, source = fixture(
            parent, "T04", templates
        )

        shutil.copyfile(
            source / first,
            dest / first,
        )

        with Dataset(dest / first, "r+") as ds:
            ds.variables["rain"][0, 0, 0] = 2.0

        original = original_summary(dest)
        conflict = sw.digest(dest / first)

        reject(com, run, "checksum mismatch")

        assert existing_swaths(dest) == {first}
        assert sw.digest(dest / first) == conflict
        assert original_summary(dest) == original
        assert not (dest / "swath_complete.json").exists()

        print("T04_DESTINATION_CONFLICT_PASS")

        # T05: Reject missing source.
        com, dest, run, source = fixture(
            parent, "T05", templates
        )

        (source / first).unlink()

        reject(com, run, "missing")

        assert not existing_swaths(dest)
        assert not (dest / "swath_complete.json").exists()

        print("T05_MISSING_SOURCE_PASS")

        # T06: Reject corrupted source.
        com, dest, run, source = fixture(
            parent, "T06", templates
        )

        with Dataset(source / first, "r+") as ds:
            ds.variables["rain"][0, 0, 0] = 3.0

        reject(com, run, "checksum mismatch")

        assert not existing_swaths(dest)
        assert not (dest / "swath_complete.json").exists()

        print("T06_CORRUPTED_SOURCE_PASS")

        # T07: Reject changed summary receipt.
        com, dest, run, source = fixture(
            parent, "T07", templates
        )

        with (dest / "summary_complete.json").open("a") as f:
            f.write("\n")

        reject(com, run, "Original summary receipt changed")

        assert not existing_swaths(dest)
        assert not (dest / "swath_complete.json").exists()

        print("T07_CHANGED_SUMMARY_RECEIPT_PASS")

        # T08: Reject corrupted original ALL.
        com, dest, run, source = fixture(
            parent, "T08", templates
        )

        with Dataset(dest / first_all, "r+") as ds:
            ds.variables["rain"][0, 0, 0] = 4.0

        reject(com, run, "Summary checksum mismatch")

        assert not existing_swaths(dest)
        assert not (dest / "swath_complete.json").exists()

        print("T08_CORRUPTED_ALL_PASS")

        # T09: Reject unexpected destination product.
        com, dest, run, source = fixture(
            parent, "T09", templates
        )

        extra = "wofs_SWT_99_20261102_1930_9999.nc"

        shutil.copyfile(
            templates / "later.nc",
            dest / extra,
        )

        reject(com, run, "Unexpected destination files")

        assert existing_swaths(dest) == {extra}
        assert not (dest / "swath_complete.json").exists()

        print("T09_UNEXPECTED_DESTINATION_FILE_PASS")

        # T10: Reject a competing lock holder.
        com, dest, run, source = fixture(
            parent, "T10", templates
        )

        with (dest / ".swath_publish.lock").open("a+b") as f:

            fcntl.flock(
                f,
                fcntl.LOCK_EX | fcntl.LOCK_NB,
            )

            reject(com, run, "Publication already active")

        assert not existing_swaths(dest)
        assert not (dest / "swath_complete.json").exists()

        print("T10_COMPETING_PUBLISHER_PASS")

        # T11: Reject an invalid completion receipt.
        com, dest, run, source = fixture(
            parent, "T11", templates
        )

        write_json(
            dest / "swath_complete.json",
            {"status": "FAIL"},
        )

        before = sw.digest(dest / "swath_complete.json")

        reject(com, run, "Completion receipt mismatch")

        assert not existing_swaths(dest)

        assert sw.digest(
            dest / "swath_complete.json"
        ) == before

        print("T11_INVALID_COMPLETION_RECEIPT_PASS")

        # T12: Reject a symbolic-link destination.
        com, dest, run, source = fixture(
            parent, "T12", templates
        )

        (dest / first).symlink_to(source / first)

        reject(com, run, "Invalid publication file")

        assert (dest / first).is_symlink()
        assert not (dest / "swath_complete.json").exists()

        print("T12_DESTINATION_SYMLINK_PASS")

        # T13: Reject incomplete completed publication.
        com, dest, run, source = fixture(
            parent, "T13", templates
        )

        invoke(com, run)

        (dest / first).unlink()

        marker = dest / "swath_complete.json"
        before = sw.digest(marker)

        reject(com, run, first.split("_")[1])

        assert not (dest / first).exists()
        assert sw.digest(marker) == before

        print("T13_INCOMPLETE_COMPLETED_PUBLICATION_PASS")

        # T14: Inject installation failure and restart.
        com, dest, run, source = fixture(
            parent, "T14", templates
        )

        original = original_summary(dest)

        real_install = sw.install_publication_file

        counter = [0]

        def interrupted_install(*args, **kwargs):

            if counter[0] == 5:
                raise RuntimeError(
                    "Injected installation failure"
                )

            real_install(*args, **kwargs)
            counter[0] += 1

        with patch.object(
            sw,
            "install_publication_file",
            interrupted_install,
        ):
            reject(
                com,
                run,
                "Injected installation failure",
            )

        assert len(existing_swaths(dest)) == 5
        assert not (dest / "swath_complete.json").exists()
        assert original_summary(dest) == original

        log = invoke(com, run)

        assert (
            f"POST_SWATH_PUBLICATION_FILES_PASS "
            f"{CYCLE} 66 5"
        ) in log

        verify_complete(dest, run)

        assert original_summary(dest) == original

        print("T14_INTERRUPTED_INSTALLATION_RESTART_PASS")

        print("PUBLICATION_TESTS_PASSED: 14")
        print("PUBLICATION_TESTS_FAILED: 0")

    print("P6_5D_SYNTHETIC_PUBLICATION_PASS")


if __name__ == "__main__":
    main()
