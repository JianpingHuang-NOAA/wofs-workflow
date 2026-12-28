#!/usr/bin/env python3

"""Publish validated WoFS plotting products into COM."""

import fcntl
import json
import os
import shutil
import tempfile

from pathlib import Path

from post_plotting import (
    env,
    read_json,
    write_json,
    validate_cycle,
    validate_installation,
    utc_now,
)

from post_swath import require, digest

import yaml

from plotting_expected_inventory import (
    FULL_FAMILIES,
    validate_full_inventory,
)


def verify_file(path, metadata):
    require(
        path.is_file() and not path.is_symlink(),
        f"Missing or invalid PNG: {path}",
    )

    require(
        path.stat().st_size == metadata["bytes"],
        f"File size mismatch: {path}",
    )

    require(
        digest(path) == metadata["sha256"],
        f"Checksum mismatch: {path}",
    )


def verify_inventory(directory, inventory):
    actual = {
        path.name
        for path in directory.glob("*.png")
    }

    expected = set(inventory)

    require(
        actual == expected,
        f"PNG inventory mismatch: {directory}",
    )

    for name, metadata in sorted(inventory.items()):
        require(
            Path(name).name == name
            and name.endswith(".png"),
            f"Invalid PNG filename: {name}",
        )

        verify_file(directory / name, metadata)


def copy_verified(source, destination, metadata):
    verify_file(source, metadata)

    shutil.copy2(source, destination)

    verify_file(destination, metadata)


def sync_directory(directory):
    fd = os.open(directory, os.O_RDONLY)

    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def publish_domain_maps(source, destination, inventory):
    # Reject conflicting existing domain maps.
    # All checks are performed before installing new maps.
    for name, metadata in sorted(inventory.items()):
        target = destination / name

        if target.exists() or target.is_symlink():
            verify_file(target, metadata)

    for name, metadata in sorted(inventory.items()):
        target = destination / name

        if target.exists():
            continue

        fd, temporary = tempfile.mkstemp(
            prefix=f".{name}.",
            dir=destination,
        )

        os.close(fd)
        temporary = Path(temporary)

        try:
            copy_verified(
                source / name,
                temporary,
                metadata,
            )

            os.replace(temporary, target)

        finally:
            temporary.unlink(missing_ok=True)

    sync_directory(destination)


def publish():
    cycle = env("PLOT_CYCLE")
    validate_cycle(cycle)

    data = Path(env("DATA"))
    source = Path(env("PLOT_IMAGE_DIR"))
    destination = Path(env("COMOUT"))

    hhmm = cycle[8:]

    cycle_source = source / hhmm
    cycle_destination = destination / hhmm

    manifest_path = data / "plotting_inputs.json"
    inventory_path = data / "plotting_inventory.json"
    driver_path = data / "plotting_driver_complete.txt"
    config_path = Path(env("PLOT_CONFIG"))

    manifest = read_json(manifest_path)
    inventory = read_json(inventory_path)

    require(
        manifest["status"] == "PASS",
        "Input preparation did not pass",
    )

    require(
        inventory["status"] == "PASS",
        "Plotting validation did not pass",
    )

    require(
        manifest["cycle"] == cycle
        and inventory["cycle"] == cycle,
        "Publication cycle mismatch",
    )

    pin = validate_installation()

    require(
        manifest["post_pin"] == pin
        and inventory["post_pin"] == pin,
        "POST installation pin mismatch",
    )

    require(
        inventory["inputs_sha256"] == digest(manifest_path),
        "Input manifest changed after validation",
    )

    require(
        inventory["config_sha256"] == digest(config_path),
        "Runtime configuration changed after validation",
    )

    require(
        inventory["driver_receipt_sha256"]
        == digest(driver_path),
        "Driver receipt changed after validation",
    )

    require(
        inventory["plot_families"]
        == manifest["plot_families"],
        "Plotting family mismatch",
    )

    scope = inventory["validation_scope"]

    require(
        scope in {
            "default_timestep_inventory",
            "full_family_inventory",
        },
        "Publication requires complete product validation",
    )

    families = set(inventory["plot_families"])

    completeness = {}

    if scope == "full_family_inventory":

        config = yaml.safe_load(
            config_path.read_text()
        )

        completeness = validate_full_inventory(
            homewofs=env("HOMEwofs"),
            post_install=env("POST_INSTALL"),
            config=config,
            cycle=cycle,
            cycle_pngs=inventory["cycle_pngs"],
            domain_pngs=inventory["domain_pngs"],
        )

        for key, expected in completeness.items():

            require(
                inventory.get(key) == expected,
                f"Completeness metadata mismatch: {key}",
            )

        print("PUBLICATION_FULL_FAMILY_INVENTORY_PASS")

    else:

        require(
            families in (
                {"domain", "timestep"},
                {"timestep"},
            ),
            "Invalid timestep-only publication scope",
        )

    cycle_pngs = inventory["cycle_pngs"]
    domain_pngs = inventory["domain_pngs"]

    require(
        len(cycle_pngs) == inventory["cycle_png_count"],
        "Cycle inventory count mismatch",
    )

    require(
        len(domain_pngs) == inventory["domain_png_count"],
        "Domain inventory count mismatch",
    )

    print("===== VERIFY SOURCE PNG INVENTORIES =====")

    verify_inventory(cycle_source, cycle_pngs)
    verify_inventory(source, domain_pngs)

    destination.mkdir(parents=True, exist_ok=True)

    lock_path = destination / ".plotting_publish.lock"

    with lock_path.open("a") as lock:

        print(f"Acquiring publication lock: {lock_path}")

        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)

        receipt_path = (
            cycle_destination / "plotting_complete.json"
        )

        # Idempotent publication:
        # accept an existing cycle only if it is identical.
        if cycle_destination.exists():

            require(
                receipt_path.is_file(),
                "Existing cycle has no completion receipt",
            )

            receipt = read_json(receipt_path)

            require(
                receipt.get("status") == "PASS"
                and receipt.get("cycle") == cycle,
                "Existing publication receipt is invalid",
            )

            require(
                receipt.get("post_pin") == pin
                and receipt.get("plot_families")
                == inventory["plot_families"],
                "Existing publication configuration differs",
            )

            require(
                receipt.get("cycle_pngs") == cycle_pngs
                and receipt.get("domain_pngs") == domain_pngs,
                "Existing publication differs from this run",
            )

            require(
                receipt.get("validation_scope") == scope,
                "Existing publication scope differs",
            )

            require(
                receipt.get("input_receipts")
                == manifest["inputs"]["receipts"],
                "Existing publication input provenance differs",
            )

            for key, expected in completeness.items():

                require(
                    receipt.get(key) == expected,
                    f"Existing completeness metadata differs: {key}",
                )

            verify_inventory(
                cycle_destination,
                cycle_pngs,
            )

            for name, metadata in domain_pngs.items():
                verify_file(destination / name, metadata)

            print("PLOTTING_ALREADY_PUBLISHED_PASS")
            return

        # Stage the complete cycle on the destination filesystem.
        temporary = Path(tempfile.mkdtemp(
            prefix=f".plotting.{hhmm}.",
            dir=destination,
        ))

        try:
            print("===== STAGE CYCLE PNG PRODUCTS =====")

            for name, metadata in sorted(cycle_pngs.items()):

                copy_verified(
                    cycle_source / name,
                    temporary / name,
                    metadata,
                )

            verify_inventory(temporary, cycle_pngs)

            print("===== PUBLISH DOMAIN MAPS =====")

            publish_domain_maps(
                source,
                destination,
                domain_pngs,
            )

            receipt = {
                "status": "PASS",
                "cycle": cycle,
                "post_pin": pin,
                "source": str(source),
                "plot_families": inventory["plot_families"],
                "validation_scope":
                    inventory["validation_scope"],
                "forecast_timesteps":
                    inventory["forecast_timesteps"],
                "cycle_png_count": len(cycle_pngs),
                "domain_png_count": len(domain_pngs),
                "cycle_pngs": cycle_pngs,
                "domain_pngs": domain_pngs,
                "input_receipts":
                    manifest["inputs"]["receipts"],
                "inventory_sha256": digest(inventory_path),
                "inputs_sha256": digest(manifest_path),
                "published_at": utc_now(),
            }

            receipt.update(completeness)

            write_json(
                temporary / "plotting_complete.json",
                receipt,
            )

            sync_directory(temporary)

            # Publish the entire cycle directory together.
            require(
                not cycle_destination.exists(),
                "Cycle destination appeared during publication",
            )

            # Match the destination directory permissions before
            # publishing the fully validated cycle.
            publication_mode = destination.stat().st_mode & 0o7777

            temporary.chmod(publication_mode)

            sync_directory(temporary)

            os.rename(temporary, cycle_destination)

            sync_directory(destination)

        finally:
            if temporary.exists():
                shutil.rmtree(temporary)

        verify_inventory(
            cycle_destination,
            cycle_pngs,
        )

        require(
            receipt_path.is_file(),
            "Missing published completion receipt",
        )

        print(f"Published cycle PNGs: {len(cycle_pngs)}")
        print(f"Published domain PNGs: {len(domain_pngs)}")
        print(f"Receipt: {receipt_path}")

        print("PLOTTING_PUBLICATION_PASS")


if __name__ == "__main__":
    publish()
