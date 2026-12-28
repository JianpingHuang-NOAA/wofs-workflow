#!/usr/bin/env python3

"""Prepare and validate NCO-style WoFS plotting products."""

import configparser
import json
import os
import re
import sys

from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import yaml

from PIL import Image

from post_swath import require, digest, product_names

from plotting_expected_inventory import (
    FULL_FAMILIES,
    validate_full_inventory,
)


PLOT_FAMILIES = (
    "domain",
    "timestep",
    "member",
    "paintball",
    "swath",
    "severe",
    "hourly",
    "qpf",
)

DOMAIN_MAPS = {
    "basemap.png",
    "counties.png",
    "cwas.png",
    "cwsus.png",
    "roads.png",
    "scars.png",
    "svi.png",
}

PRODUCTS = ("ALL", "SWT", "30M", "60M")


def env(name):
    value = os.environ.get(name)
    require(bool(value), f"Missing environment variable: {name}")
    return value


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def read_json(path):
    require(path.is_file(), f"Missing JSON file: {path}")

    with path.open() as stream:
        return json.load(stream)


def write_json(path, data):
    temporary = path.with_name(path.name + ".tmp")

    with temporary.open("w") as stream:
        json.dump(data, stream, indent=2, sort_keys=True)
        stream.write("\n")

    os.replace(temporary, path)


def validate_cycle(cycle):
    require(
        re.fullmatch(r"\d{10}(00|30)", cycle),
        f"Invalid cycle: {cycle}",
    )

    datetime.strptime(cycle, "%Y%m%d%H%M")


def forecast_intervals(cycle):
    return 72 if cycle.endswith("00") else 36


def selected_families():
    raw = os.environ.get(
        "PLOT_FAMILIES",
        ",".join(PLOT_FAMILIES),
    )

    families = [item.strip() for item in raw.split(",")]

    require(
        all(item in PLOT_FAMILIES for item in families),
        f"Invalid plotting families: {families}",
    )

    require(
        len(families) == len(set(families)),
        "Duplicate plotting families",
    )

    require(
        any(item != "domain" for item in families),
        "Domain-only execution is not supported",
    )

    return families


def validate_installation():
    home = Path(env("HOMEwofs"))
    install = Path(env("POST_INSTALL")).resolve()

    external = configparser.ConfigParser()
    external.read(home / "Externals.cfg")

    expected = external["POST"]["hash"].strip()

    pin_file = install / "POST_PIN"

    require(pin_file.is_file(), f"Missing {pin_file}")

    actual = pin_file.read_text().strip()

    require(
        actual == expected,
        f"POST pin mismatch: {actual} != {expected}",
    )

    require(
        (install / "wofs/scripts/run_post.py").is_file(),
        "Missing installed plotting driver",
    )

    print(f"POST_PIN_PASS: {actual}")

    return actual


def expected_products(cycle):
    return {
        product: set(product_names(cycle, product))
        for product in PRODUCTS
    }


def validate_receipt(path, cycle, expected, need_status):
    receipt = read_json(path)

    require(
        str(receipt.get("cycle")) == cycle,
        f"Receipt cycle mismatch: {path}",
    )

    if need_status:
        require(
            receipt.get("status") == "PASS",
            f"Receipt status is not PASS: {path}",
        )

    checksums = receipt.get("sha256")

    require(
        isinstance(checksums, dict),
        f"Missing SHA-256 inventory: {path}",
    )

    require(
        set(checksums) == expected,
        f"Receipt inventory mismatch: {path}",
    )

    require(
        receipt.get("files") == len(expected),
        f"Receipt file count mismatch: {path}",
    )

    for name, checksum in checksums.items():
        require(
            re.fullmatch(r"[0-9a-f]{64}", checksum),
            f"Invalid checksum: {name}",
        )

    return receipt


def validate_inputs(cycle, source):
    expected = expected_products(cycle)

    summary_path = source / "summary_complete.json"
    swath_path = source / "swath_complete.json"

    summary = validate_receipt(
        summary_path,
        cycle,
        expected["ALL"],
        False,
    )

    swath = validate_receipt(
        swath_path,
        cycle,
        expected["SWT"] | expected["30M"] | expected["60M"],
        True,
    )

    pin = validate_installation()

    for path, receipt in ((summary_path, summary), (swath_path, swath)):
        require(
            receipt.get("post_pin") == pin,
            f"Input files are from a different POST commit: {path}",
        )

    summary_hash = digest(summary_path)
    swath_hash = digest(swath_path)

    require(
        swath["summary_receipt_sha256"] == summary_hash,
        "SWATH/SUMMARY receipt checksum mismatch",
    )

    require(
        swath["summary_sha256"] == summary["sha256"],
        "SWATH/SUMMARY product checksum mismatch",
    )

    for product in ("SWT", "30M", "60M"):
        require(
            swath["counts"][product] == len(expected[product]),
            f"SWATH product count mismatch: {product}",
        )

    checksums = {
        **summary["sha256"],
        **swath["sha256"],
    }

    for product, names in expected.items():

        actual = {
            path.name
            for path in source.glob(f"wofs_{product}_*.nc")
        }

        require(
            actual == names,
            f"{product}: missing={sorted(names - actual)}, "
            f"extra={sorted(actual - names)}",
        )

        print(f"{product}: {len(names)} files")

    print("Verifying upstream NetCDF checksums...", flush=True)

    for name, checksum in sorted(checksums.items()):
        path = source / name

        require(
            path.is_file() and path.stat().st_size > 0,
            f"Missing or empty input: {path}",
        )

        require(
            digest(path) == checksum,
            f"Input checksum mismatch: {path}",
        )

    print(f"INPUT_CHECKSUM_PASS: {len(checksums)} files")

    return {
        "counts": {
            key: len(value)
            for key, value in expected.items()
        },
        "sha256": checksums,
        "receipts": {
            summary_path.name: summary_hash,
            swath_path.name: swath_hash,
        },
    }


def prepare():
    cycle = env("PLOT_CYCLE")
    validate_cycle(cycle)

    data = Path(env("DATA"))
    source = Path(env("COMIN")).resolve()
    postpath = Path(env("PLOT_POSTPATH"))
    config = Path(env("PLOT_CONFIG"))
    template = Path(env("PLOT_TEMPLATE"))
    geo = Path(env("PLOT_GEO")).resolve()

    families = selected_families()
    pin = validate_installation()

    nproc = int(env("PLOT_NPROC"))
    require(nproc > 0, "PLOT_NPROC must be positive")

    require(geo.is_file(), f"Missing GEOGRID: {geo}")

    # A run must use a new workspace.
    require(
        not postpath.exists(),
        f"POST workspace already exists: {postpath}",
    )

    require(
        not config.exists(),
        f"Runtime configuration already exists: {config}",
    )

    inputs = validate_inputs(cycle, source)

    date = cycle[:8]
    hhmm = cycle[8:]
    nt = forecast_intervals(cycle)

    stage = postpath / date / "summary_files" / hhmm
    stage.mkdir(parents=True)

    for name in sorted(inputs["sha256"]):
        (stage / name).symlink_to(
            (source / name).resolve(strict=True)
        )

    with template.open() as stream:
        cfg = yaml.safe_load(stream)

    cfg.update({
        "grid": "WRF",
        "grid_dx": 3,
        "rundate": date,
        "date_ext": "",
        "first_hour": 0,
        "process_times": [hhmm],
        "steps": {
            "summary": False,
            "swt": False,
            "swath_30m": False,
            "swath_60m": False,
            "web": False,
            "plots": True,
        },
        "compress": False,
        "post_mode": "after",
        "dt": 5,
        "nt": 72,
        "nt_half_hour": 36,
        "n_members": 18,
        "nproc": nproc,
        "ninit": 1,
        "fcstpath": str(data / "UNUSED_FCST"),
        "domainpath": str(geo),
        "domain_subdir": "",
        "postpath": str(postpath) + "/",
        "out_suffix": "",
        "plot_families": families,
    })

    with config.open("x") as stream:
        yaml.safe_dump(cfg, stream, sort_keys=False)

    manifest = {
        "status": "PASS",
        "cycle": cycle,
        "source": str(source),
        "post_pin": pin,
        "forecast_intervals": nt,
        "forecast_timesteps": nt + 1,
        "plot_families": families,
        "geo": str(geo),
        "geo_sha256": digest(geo),
        "template_sha256": digest(template),
        "config_sha256": digest(config),
        "inputs": inputs,
        "created_at": utc_now(),
    }

    write_json(data / "plotting_inputs.json", manifest)

    print(f"Staged NetCDF files: {len(inputs['sha256'])}")
    print(f"Forecast timesteps: {nt + 1}")
    print(f"Plotting families: {families}")
    print(f"Runtime configuration: {config}")
    print("PLOTTING_PREPARE_PASS")


def validate_png(path):
    require(
        path.is_file() and not path.is_symlink(),
        f"Invalid PNG path: {path}",
    )

    with Image.open(path) as image:
        require(image.format == "PNG", f"Not PNG: {path}")
        image.verify()

    with Image.open(path) as image:
        image.load()

        require(
            image.width > 0 and image.height > 0,
            f"Invalid image dimensions: {path}",
        )

        width, height = image.size

    return {
        "bytes": path.stat().st_size,
        "width": width,
        "height": height,
        "sha256": digest(path),
    }


def check():
    cycle = env("PLOT_CYCLE")
    validate_cycle(cycle)

    data = Path(env("DATA"))
    config = Path(env("PLOT_CONFIG"))
    image_root = Path(env("PLOT_IMAGE_DIR"))
    cycle_root = image_root / cycle[8:]

    # Do not retain an old successful validation marker.
    (data / "plotting_inventory.json").unlink(missing_ok=True)

    manifest = read_json(data / "plotting_inputs.json")

    require(manifest["status"] == "PASS", "Invalid input manifest")
    require(manifest["cycle"] == cycle, "Input cycle mismatch")

    require(
        manifest["post_pin"] == validate_installation(),
        "POST installation changed",
    )

    require(
        manifest["config_sha256"] == digest(config),
        "Runtime configuration changed",
    )

    marker = data / "plotting_driver_complete.txt"

    require(marker.is_file(), "Missing driver completion receipt")

    driver = dict(
        line.split("=", 1)
        for line in marker.read_text().splitlines()
        if "=" in line
    )

    require(driver.get("status") == "PASS", "Driver did not pass")
    require(driver.get("cycle") == cycle, "Driver cycle mismatch")

    families = manifest["plot_families"]

    cycle_files = sorted(cycle_root.glob("*.png"))
    domain_files = sorted(image_root.glob("*.png"))

    require(bool(cycle_files), "No cycle PNG files")

    require(
        len(cycle_files) == int(driver["cycle_png_count"]),
        "Cycle PNG count differs from driver receipt",
    )

    require(
        len(domain_files) == int(driver["domain_png_count"]),
        "Domain PNG count differs from driver receipt",
    )

    if "domain" in families:
        require(
            {path.name for path in domain_files} == DOMAIN_MAPS,
            "Domain map inventory mismatch",
        )

    nt = forecast_intervals(cycle)
    expected_times = set(range(0, nt * 5 + 1, 5))

    by_time = defaultdict(set)

    for path in cycle_files:
        match = re.fullmatch(
            r"(.+)_f(\d{3})\.png",
            path.name,
        )

        if match:
            product, lead = match.groups()
            by_time[int(lead)].add(product)

    validation_scope = "integrity_only"
    completeness = {}

    # Exact baseline for the validated timestep-only configuration.
    if set(families) in (
        {"domain", "timestep"},
        {"timestep"},
    ):
        require(
            set(by_time) == expected_times,
            "Forecast-time coverage mismatch",
        )

        reference = by_time[0]

        require(
            len(reference) == 61,
            "Expected 61 default timestep products",
        )

        for lead in sorted(expected_times):
            require(
                by_time[lead] == reference,
                f"Inconsistent products at F{lead:03d}",
            )

        require(
            len(cycle_files) == 61 * (nt + 1),
            "Unexpected timestep PNG count",
        )

        validation_scope = "default_timestep_inventory"

    print("Validating PNG integrity and checksums...", flush=True)

    cycle_inventory = {
        path.name: validate_png(path)
        for path in cycle_files
    }

    domain_inventory = {
        path.name: validate_png(path)
        for path in domain_files
    }

    result = {
        "status": "PASS",
        "cycle": cycle,
        "post_pin": manifest["post_pin"],
        "plot_families": families,
        "validation_scope": validation_scope,
        "forecast_timesteps": nt + 1,
        "cycle_png_count": len(cycle_inventory),
        "domain_png_count": len(domain_inventory),
        "cycle_pngs": cycle_inventory,
        "domain_pngs": domain_inventory,
        "inputs_sha256": digest(data / "plotting_inputs.json"),
        "config_sha256": digest(config),
        "driver_receipt_sha256": digest(marker),
        "validated_at": utc_now(),
    }

    if set(result["plot_families"]) == FULL_FAMILIES:

        config = yaml.safe_load(
            Path(env("PLOT_CONFIG")).read_text()
        )

        completeness = validate_full_inventory(
            homewofs=env("HOMEwofs"),
            post_install=env("POST_INSTALL"),
            config=config,
            cycle=cycle,
            cycle_pngs=result["cycle_pngs"],
            domain_pngs=result["domain_pngs"],
        )

        result.update(completeness)

        validation_scope = completeness["validation_scope"]

        print("FULL_FAMILY_INVENTORY_PASS")

    write_json(data / "plotting_inventory.json", result)

    print(f"Cycle PNGs: {len(cycle_inventory)}")
    print(f"Domain PNGs: {len(domain_inventory)}")
    print(f"Validation scope: {validation_scope}")
    print("PLOTTING_CHECK_PASS")


def main():
    if len(sys.argv) != 2:
        raise SystemExit(
            "Usage: post_plotting.py prepare|check"
        )

    if sys.argv[1] == "prepare":
        prepare()
    elif sys.argv[1] == "check":
        check()
    else:
        raise SystemExit(f"Unknown mode: {sys.argv[1]}")


if __name__ == "__main__":
    main()
