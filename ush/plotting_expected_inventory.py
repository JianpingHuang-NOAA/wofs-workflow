#!/usr/bin/env python3
"""Strict plotting inventory for the validated WRF 3-km configuration."""

import hashlib
import json
from pathlib import Path


REFERENCE_NAME = "plotting_inventory_wrf3km_18mem.json"

FULL_FAMILIES = {
    "domain",
    "timestep",
    "member",
    "paintball",
    "swath",
    "severe",
    "hourly",
    "qpf",
}

EXPECTED_COUNTS = {
    180: 7841,
    360: 15530,
}

GROUP_COUNTS = {
    "every_5min": 201,
    "from_30min": 8,
    "hourly": 49,
    "qpf_3hr": 9,
    "qpf_6hr": 9,
}

GROUP_SCHEDULES = {
    "every_5min": list(range(0, 361, 5)),
    "from_30min": list(range(30, 361, 5)),
    "hourly": list(range(60, 361, 60)),
    "qpf_3hr": [180, 360],
    "qpf_6hr": [360],
}

DOMAIN_MAPS = {
    "basemap.png",
    "counties.png",
    "cwas.png",
    "cwsus.png",
    "roads.png",
    "scars.png",
    "svi.png",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(path):
    h = hashlib.sha256()

    with Path(path).open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)

    return h.hexdigest()


def load_reference(homewofs):
    path = Path(homewofs) / "parm/post" / REFERENCE_NAME

    require(path.is_file(), f"Missing reference: {path}")

    reference = json.loads(path.read_text())

    require(
        reference["schema_version"] == 1,
        "Unsupported plotting reference schema",
    )

    require(
        set(reference["plot_families"]) == FULL_FAMILIES,
        "Invalid reference plotting families",
    )

    require(
        set(reference["domain_maps"]) == DOMAIN_MAPS
        and len(reference["domain_maps"]) == 7,
        "Invalid reference domain maps",
    )

    groups = reference["product_groups"]

    require(
        set(groups) == set(GROUP_COUNTS),
        "Invalid plotting product groups",
    )

    all_products = []

    for name, count in GROUP_COUNTS.items():
        group = groups[name]
        products = group["products"]

        require(
            len(products) == count,
            f"Incorrect product count: {name}",
        )

        require(
            group["lead_minutes_6h"] == GROUP_SCHEDULES[name],
            f"Incorrect lead-time schedule: {name}",
        )

        for product in products:
            require(
                isinstance(product, str)
                and bool(product)
                and Path(product).name == product,
                f"Invalid product name: {product}",
            )

        all_products.extend(products)

    require(
        len(all_products) == len(set(all_products)) == 276,
        "Duplicate or incomplete reference products",
    )

    return reference


def validate_native_configuration(reference, post_install):
    install = Path(post_install).resolve()

    pin = (install / "POST_PIN").read_text().strip()

    require(
        pin == reference["post_pin"],
        f"Unsupported POST pin: {pin}",
    )

    checksums = reference["native_config_sha256"]

    require(
        len(checksums) == 8,
        "Incomplete native configuration provenance",
    )

    for filename, expected in checksums.items():
        path = (install / filename).resolve()

        require(
            path.is_relative_to(install),
            f"Invalid native configuration path: {filename}",
        )

        require(
            path.is_file(),
            f"Missing native configuration: {path}",
        )

        require(
            sha256(path) == expected,
            f"Native configuration checksum mismatch: {filename}",
        )

    return pin


def validate_runtime_configuration(reference, config, cycle):
    require(
        len(cycle) == 12 and cycle.isdigit()
        and cycle[-2:] in {"00", "30"},
        f"Unsupported forecast cycle: {cycle}",
    )

    for key in (
        "grid",
        "grid_dx",
        "n_members",
        "dt",
        "include_smoke",
        "tropical",
    ):
        require(
            key in config and config[key] == reference[key],
            f"Unsupported plotting configuration: {key}",
        )

    families = config.get("plot_families") or []

    require(
        set(families) == FULL_FAMILIES
        and len(families) == len(FULL_FAMILIES),
        "Full plotting family selection required",
    )

    overrides = config.get("overrides") or {}

    require(
        not overrides.get("plots"),
        "Custom plotting overrides are not supported",
    )

    require(
        not overrides.get("swath_variables"),
        "Custom swath variables are not supported",
    )

    require(
        config.get("nt") == 72
        and config.get("nt_half_hour") == 36,
        "Unsupported forecast duration configuration",
    )

    require(
        str(config.get("rundate")) == cycle[:8],
        "Runtime date does not match forecast cycle",
    )

    require(
        config.get("process_times") == [cycle[8:]],
        "Runtime initialization does not match forecast cycle",
    )

    return 360 if cycle.endswith("00") else 180


def expected_inventory(reference, forecast_minutes):
    require(
        forecast_minutes in EXPECTED_COUNTS,
        f"Unsupported forecast duration: {forecast_minutes}",
    )

    names = set()

    for group in reference["product_groups"].values():
        for product in group["products"]:
            for lead in group["lead_minutes_6h"]:
                if lead <= forecast_minutes:
                    names.add(f"{product}_f{lead:03d}.png")

    require(
        len(names) == EXPECTED_COUNTS[forecast_minutes],
        "Generated inventory count mismatch",
    )

    require(
        len(names)
        == reference["expected_cycle_png_count"][
            str(forecast_minutes)
        ],
        "Reference inventory count mismatch",
    )

    return names, set(reference["domain_maps"])


def validate_exact_inventory(expected, actual, label):
    expected = set(expected)
    actual = set(actual)

    missing = sorted(expected - actual)
    unexpected = sorted(actual - expected)

    if missing or unexpected:
        raise ValueError(
            f"{label}: inventory mismatch; "
            f"missing={len(missing)}, "
            f"unexpected={len(unexpected)}; "
            f"missing examples={missing[:10]}; "
            f"unexpected examples={unexpected[:10]}"
        )


def validate_full_inventory(
    homewofs,
    post_install,
    config,
    cycle,
    cycle_pngs,
    domain_pngs,
):
    reference = load_reference(homewofs)

    validate_native_configuration(reference, post_install)

    minutes = validate_runtime_configuration(
        reference, config, cycle
    )

    expected_cycle, expected_domain = expected_inventory(
        reference, minutes
    )

    validate_exact_inventory(
        expected_cycle, cycle_pngs, "Forecast PNGs"
    )

    validate_exact_inventory(
        expected_domain, domain_pngs, "Domain PNGs"
    )

    return {
        "validation_scope": "full_family_inventory",
        "forecast_minutes": minutes,
        "expected_cycle_png_count": len(expected_cycle),
        "expected_domain_png_count": len(expected_domain),
        "reference_sha256": sha256(
            Path(homewofs) / "parm/post" / REFERENCE_NAME
        ),
    }
