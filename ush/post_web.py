#!/usr/bin/env python3
"""Prepare and validate WoFS WEB postprocessing."""

import json
import os
import sys

from pathlib import Path

import yaml

from netCDF4 import Dataset

from post_swath import (
    require,
    digest,
    product_names,
    inventory,
    check_header,
    validate_summary,
    built_post_commit,
)

PRODUCTS = ("ALL", "SWT", "30M", "60M")


def prepare(cycle, root):

    relative = Path(
        cycle[:8], "summary_files", cycle[8:]
    )

    base = Path(os.environ["POST_COM_DIR"])
    require(base.is_absolute(), "POST_COM_DIR must be absolute")

    source = (base / relative).resolve()

    summary = validate_summary(cycle, source)

    summary_path = source / "summary_complete.json"
    swath_path = source / "swath_complete.json"

    require(
        swath_path.is_file() and not swath_path.is_symlink(),
        "Missing valid swath completion receipt",
    )

    swath = json.loads(swath_path.read_text())

    require(swath["cycle"] == cycle, "Swath cycle mismatch")
    require(swath["status"] == "PASS", "Swath not complete")
    require(
        swath.get("post_pin") == built_post_commit(),
        "Swath files are from a different POST commit",
    )

    require(
        swath["summary_receipt_sha256"] == digest(summary_path),
        "Summary receipt mismatch",
    )

    require(
        swath["summary_sha256"] == summary["sha256"],
        "Summary checksum mismatch",
    )

    expected = {
        kind: set(product_names(cycle, kind))
        for kind in PRODUCTS
    }

    counts = {
        kind: len(expected[kind])
        for kind in PRODUCTS[1:]
    }

    require(swath["counts"] == counts, "Swath count mismatch")

    swath_names = set().union(
        *(expected[k] for k in PRODUCTS[1:])
    )

    require(
        set(swath["sha256"]) == swath_names,
        "Swath checksum inventory mismatch",
    )

    require(
        swath["files"] == len(swath_names),
        "Swath file count mismatch",
    )

    hashes = {
        **summary["sha256"],
        **swath["sha256"],
    }

    for kind in PRODUCTS:

        inventory(source, kind, expected[kind])

        for name in sorted(expected[kind]):

            path = source / name

            require(
                path.is_file() and not path.is_symlink(),
                f"Invalid input: {path}",
            )

            if kind != "ALL":
                check_header(path, swath=True)

                require(
                    digest(path) == hashes[name],
                    f"Checksum mismatch: {path}",
                )

        print("POST_WEB_INPUT_PASS", kind, len(expected[kind]))

    out = root / "POST" / relative

    require(not out.exists(), f"Output already exists: {out}")

    out.mkdir(parents=True)

    for name in sorted(hashes):
        (out / name).symlink_to(source / name)

    cfg = yaml.safe_load(
        (root / "template.yaml").read_text()
    )

    cfg.update(
        rundate=cycle[:8],
        date_ext="",
        first_hour=0,
        process_times=[cycle[8:]],
        out_suffix="",
        dt=5,
        nt=len(expected["ALL"]) - 1,
        nproc=int(os.environ.get("SLURM_CPUS_PER_TASK", "4")),
        ninit=1,
        post_mode="after",
        member_prefix=None,
        fcstpath=str(root / "UNUSED_FCST"),
        postpath=str(root / "POST") + "/",
    )

    cfg["steps"] = {
        key: key == "web"
        for key in cfg["steps"]
    }

    require(cfg["steps"]["web"], "WEB step not enabled")

    require(
        (cfg.get("overrides") or {}).get("web_configs") is None,
        "Use default WEB configuration",
    )

    (root / "run_config.yaml").write_text(
        yaml.safe_dump(cfg, sort_keys=False)
    )

    provenance = {
        "cycle": cycle,
        "source": str(source),
        "summary_receipt_sha256": digest(summary_path),
        "swath_receipt_sha256": digest(swath_path),
        "sha256": hashes,
    }

    (root / "web_inputs.json").write_text(
        json.dumps(provenance, indent=2) + "\n"
    )

    print("POST_WEB_PREPARE_PASS", cycle, len(hashes))


def check(cycle, root):

    relative = Path(
        cycle[:8], "summary_files", cycle[8:]
    )

    out = root / "POST" / relative

    inputs = json.loads(
        (root / "web_inputs.json").read_text()
    )

    require(inputs["cycle"] == cycle, "Input cycle mismatch")

    source = Path(inputs["source"])

    for receipt in ("summary", "swath"):

        require(
            digest(source / f"{receipt}_complete.json")
            == inputs[f"{receipt}_receipt_sha256"],
            f"Changed {receipt} receipt",
        )

    for name in inputs["sha256"]:

        path = out / name

        require(path.is_symlink(), f"Missing input link: {path}")

        require(
            path.resolve() == (source / name).resolve(),
            f"Changed input link: {path}",
        )

    expected = {
        name.replace("wofs_ALL_", "wofs_WEB_", 1)
        for name in product_names(cycle, "ALL")
    }

    inventory(out, "WEB", expected)

    hashes = {}
    variables = {}

    for name in sorted(expected):

        path = out / name

        require(
            path.is_file()
            and not path.is_symlink()
            and path.stat().st_size > 0,
            f"Invalid WEB output: {path}",
        )

        with Dataset(path) as ds:

            require(
                {"xlat", "xlon"} <= set(ds.variables),
                f"Missing WEB coordinates: {name}",
            )

            require(
                len(ds.variables) > 2,
                f"Empty WEB product: {name}",
            )

            variables[name] = sorted(ds.variables)

        hashes[name] = digest(path)

    report = {
        "cycle": cycle,
        "files": len(expected),
        "sha256": hashes,
        "variables": variables,
        "status": "PASS",
    }

    (root / "web_inventory.json").write_text(
        json.dumps(report, indent=2) + "\n"
    )

    print("POST_WEB_INVENTORY_PASS", cycle, len(expected))


if __name__ == "__main__":

    phase, cycle, directory = sys.argv[1:]

    root = Path(directory).resolve()

    {"prepare": prepare, "check": check}[phase](cycle, root)
