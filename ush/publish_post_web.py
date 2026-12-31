#!/usr/bin/env python3
"""Publish validated WEB products without overwriting inputs."""

import fcntl
import json
import os
import sys
import tempfile

from pathlib import Path

from post_swath import (
    require,
    digest,
    product_names,
    inventory,
    sync_directory,
    built_post_commit,
)


def publish(cycle, root):

    relative = Path(
        cycle[:8], "summary_files", cycle[8:]
    )

    source = root / "POST" / relative

    inputs = json.loads(
        (root / "web_inputs.json").read_text()
    )

    report = json.loads(
        (root / "web_inventory.json").read_text()
    )

    dest = (
        Path(os.environ["POST_COM_DIR"]) / relative
    ).resolve()

    require(inputs["cycle"] == cycle, "Input cycle mismatch")
    require(report["cycle"] == cycle, "WEB cycle mismatch")
    require(report["status"] == "PASS", "WEB runtime failed")

    require(
        dest == Path(inputs["source"]).resolve(),
        "Publication destination mismatch",
    )

    expected = {
        name.replace("wofs_ALL_", "wofs_WEB_", 1)
        for name in product_names(cycle, "ALL")
    }

    hashes = report["sha256"]

    require(set(hashes) == expected, "WEB inventory mismatch")
    require(report["files"] == len(expected), "WEB count mismatch")

    inventory(source, "WEB", expected)

    lock = dest / ".web_publish.lock"

    fd = os.open(
        lock,
        os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW,
        0o664,
    )

    with os.fdopen(fd, "r+") as handle:

        fcntl.flock(
            handle,
            fcntl.LOCK_EX | fcntl.LOCK_NB,
        )

        def verify(path, checksum):

            require(
                path.is_file() and not path.is_symlink(),
                f"Invalid file: {path}",
            )

            require(
                digest(path) == checksum,
                f"Checksum mismatch: {path}",
            )

        def verify_inputs():

            for kind in ("summary", "swath"):

                verify(
                    dest / f"{kind}_complete.json",
                    inputs[f"{kind}_receipt_sha256"],
                )

            for name, checksum in inputs["sha256"].items():
                verify(dest / name, checksum)

        verify_inputs()

        for name in expected:
            verify(source / name, hashes[name])

        existing = {
            p.name for p in dest.glob("wofs_WEB_*.nc")
        }

        require(
            existing <= expected,
            "Unexpected WEB destination files",
        )

        for name in existing:
            verify(dest / name, hashes[name])

        receipt = {
            "cycle": cycle,
            "post_pin": built_post_commit(),
            "files": len(expected),
            "sha256": hashes,
            "summary_receipt_sha256":
                inputs["summary_receipt_sha256"],
            "swath_receipt_sha256":
                inputs["swath_receipt_sha256"],
            "status": "PASS",
        }

        completion = dest / "web_complete.json"

        if os.path.lexists(completion):

            require(
                completion.is_file()
                and not completion.is_symlink(),
                "Invalid WEB completion receipt",
            )

            require(
                json.loads(completion.read_text()) == receipt,
                "Conflicting WEB completion receipt",
            )

            require(existing == expected, "Incomplete WEB publication")

            print("POST_WEB_PUBLICATION_NOOP_PASS")
            print("POST_WEB_PUBLICATION_PASS", cycle, len(expected))
            return

        import shutil

        installed = 0

        for name in sorted(expected - existing):

            with tempfile.TemporaryDirectory(
                prefix=".web_stage.", dir=dest
            ) as stage:

                tmp = Path(stage) / name

                shutil.copyfile(source / name, tmp)
                tmp.chmod(0o664)

                with tmp.open("rb") as f:
                    os.fsync(f.fileno())

                verify(tmp, hashes[name])

                os.link(tmp, dest / name)
                sync_directory(dest)

            installed += 1

        inventory(dest, "WEB", expected)

        for name in expected:
            verify(dest / name, hashes[name])

        verify_inputs()

        with tempfile.TemporaryDirectory(
            prefix=".web_receipt.", dir=dest
        ) as stage:

            tmp = Path(stage) / "web_complete.json"

            with tmp.open("w") as f:
                json.dump(receipt, f, indent=2)
                f.write("\n")
                f.flush()
                os.fsync(f.fileno())

            os.link(tmp, completion)
            sync_directory(dest)

        print("POST_WEB_INSTALLED", installed)
        print("POST_WEB_REUSED", len(existing))
        print("POST_WEB_PUBLICATION_PASS", cycle, len(expected))


if __name__ == "__main__":

    cycle, directory = sys.argv[1:]

    publish(cycle, Path(directory).resolve())
