"""WoFS swath preparation, validation and COM publication."""

import hashlib
import json
import os
import sys

from datetime import datetime, timedelta
from pathlib import Path


SWATH_STEPS = ("swt", "swath_30m", "swath_60m")

SWATH_VARIABLES = {
    "comp_dz",
    "echo_tops",
    "fed",
    "hailcast",
    "rain",
    "uh_0to2",
    "uh_2to5",
    "w_up",
    "ws_80",
    "wz_0to2",
    "xlat",
    "xlon",
    "hgt",
}


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def digest(path):
    h = hashlib.sha256()

    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(8 << 20), b""):
            h.update(block)

    return h.hexdigest()


def built_post_commit():
    """Return the commit of the installed POST code."""
    return Path(os.environ["POST_INSTALL"], "POST_PIN").read_text().strip()


def product_names(cycle, product):
    start = datetime.strptime(cycle, "%Y%m%d%H%M")

    require(start.minute in (0, 30), cycle)

    nt = 36 if start.minute == 30 else 72

    indices = {
        "ALL": range(nt + 1),
        "SWT": range(nt + 1),
        "30M": range(6, nt + 1),
        "60M": range(12, nt + 1, 12),
    }[product]

    names = set()

    for t in indices:
        end = start + timedelta(minutes=5*t)

        if product in ("30M", "60M"):
            begin = end - timedelta(minutes=int(product[:-1]))
        else:
            begin = start

        names.add(
            f"wofs_{product}_{t:02d}_{cycle[:8]}_"
            f"{begin:%H%M}_{end:%H%M}.nc"
        )

    return names


def inventory(directory, product, expected):
    actual = {
        p.name for p in directory.glob(
            f"wofs_{product}_*.nc"
        )
    }

    require(
        actual == expected,
        {
            "directory": str(directory),
            "product": product,
            "missing": sorted(expected - actual),
            "extra": sorted(actual - expected),
        },
    )


def check_header(path, swath=False):
    from netCDF4 import Dataset

    require(
        path.is_file() and path.stat().st_size > 0,
        path,
    )

    product = path.name.split("_")[1]
    lead = int(path.name.split("_")[2])

    require(
        product in ("ALL", "SWT", "30M", "60M"),
        path,
    )

    require(swath == (product != "ALL"), path)

    if product == "ALL" or (
        product == "SWT" and lead == 0
    ):
        ensemble_dims = ("ne", "lat", "lon")
    else:
        ensemble_dims = ("NE", "NY", "NX")

    grid_dims = ("NY", "NX")
    ensemble_shape = (18, 300, 300)
    grid_shape = (300, 300)

    grid_variables = {"xlat", "xlon", "hgt"}
    ensemble_variables = SWATH_VARIABLES - grid_variables

    with Dataset(str(path)) as ds:

        missing = SWATH_VARIABLES - set(ds.variables)

        require(
            not missing,
            (path, "Missing variables", sorted(missing)),
        )

        for name in sorted(ensemble_variables):
            var = ds.variables[name]

            require(
                var.dimensions == ensemble_dims,
                (path, name, var.dimensions, ensemble_dims),
            )

            require(
                var.shape == ensemble_shape,
                (path, name, var.shape, ensemble_shape),
            )

        for name in sorted(grid_variables):
            var = ds.variables[name]

            require(
                var.dimensions == grid_dims,
                (path, name, var.dimensions, grid_dims),
            )

            require(
                var.shape == grid_shape,
                (path, name, var.shape, grid_shape),
            )


def validate_summary(cycle, source):
    receipt_path = source / "summary_complete.json"

    require(receipt_path.is_file(), receipt_path)

    receipt = json.loads(receipt_path.read_text())

    expected = product_names(cycle, "ALL")

    require(receipt["cycle"] == cycle, receipt_path)
    require(
        receipt.get("post_pin") == built_post_commit(),
        f"Summary files are from a different POST commit: {receipt_path}",
    )
    require(receipt["files"] == len(expected), receipt_path)

    hashes = receipt["sha256"]

    require(set(hashes) == expected, receipt_path)

    inventory(source, "ALL", expected)

    comparison = receipt.get("comparison")

    if comparison is not None:
        require(
            comparison["files"] == len(expected)
            and comparison["variables"] > 0
            and comparison["differences"] == [],
            receipt_path,
        )

    for name in sorted(expected):
        path = source / name

        require(not path.is_symlink(), path)

        check_header(path)

        require(
            digest(path) == hashes[name],
            f"Summary checksum mismatch: {path}",
        )

    print("POST_SWATH_SUMMARY_RECEIPT_PASS",
          cycle, len(expected))

    return receipt


def prepare(cycle, root):
    import yaml

    start = datetime.strptime(cycle, "%Y%m%d%H%M")

    require(start.minute in (0, 30), cycle)

    hours = 3 if start.minute == 30 else 6

    base = Path(os.environ["POST_COM_DIR"])

    require(base.is_absolute(), base)

    rel = Path(cycle[:8]) / "summary_files" / cycle[8:]

    source = (base / rel).resolve()

    receipt = validate_summary(cycle, source)

    out = root / "POST" / rel

    require(not out.exists(), out)

    out.mkdir(parents=True)

    for name in sorted(receipt["sha256"]):
        (out / name).symlink_to(source / name)

    cfg = yaml.safe_load(
        (root / "template.yaml").read_text()
    )

    require(
        set(SWATH_STEPS).issubset(cfg["steps"]),
        cfg["steps"],
    )

    cfg.update(
        rundate=cycle[:8],
        date_ext="",
        out_suffix="",
        first_hour=0,
        process_times=[cycle[8:]],
        nt=hours * 12,
        dt=5,
        ninit=1,
        nproc=int(os.getenv("SLURM_CPUS_PER_TASK", "8")),
        post_mode="after",
        member_prefix=None,
        file_prefix="wrfwof_d01",
        fcstpath=str(root / "UNUSED_FCST"),
        postpath=str(root / "POST") + "/",
    )

    require(cfg["nproc"] > 0, cfg["nproc"])

    cfg["steps"] = {
        step: step in SWATH_STEPS
        for step in cfg["steps"]
    }

    require(
        cfg.get("overrides", {}).get("swath_variables")
        is None,
        "Production swaths must use pinned defaults",
    )

    (root / "run_config.yaml").write_text(
        yaml.safe_dump(cfg, sort_keys=False)
    )

    provenance = {
        "cycle": cycle,
        "source": str(source),
        "summary_receipt_sha256": digest(
            source / "summary_complete.json"
        ),
        "summary_sha256": receipt["sha256"],
    }

    (root / "swath_inputs.json").write_text(
        json.dumps(provenance, indent=2) + "\n"
    )

    print("POST_SWATH_PREPARE_PASS",
          cycle, len(receipt["sha256"]), cfg["nproc"])


def check(cycle, root):
    rel = Path(cycle[:8]) / "summary_files" / cycle[8:]

    out = root / "POST" / rel

    provenance = json.loads(
        (root / "swath_inputs.json").read_text()
    )

    require(provenance["cycle"] == cycle, provenance)

    source = Path(provenance["source"])

    require(
        digest(source / "summary_complete.json")
        == provenance["summary_receipt_sha256"],
        "Summary receipt changed during swath processing",
    )

    expected_all = product_names(cycle, "ALL")

    inventory(out, "ALL", expected_all)

    for name in sorted(expected_all):
        path = out / name

        require(
            path.is_symlink()
            and path.resolve() == (source / name).resolve(),
            path,
        )

    counts = {}
    hashes = {}

    for product in ("SWT", "30M", "60M"):
        expected = product_names(cycle, product)

        inventory(out, product, expected)

        for name in sorted(expected):
            path = out / name

            require(not path.is_symlink(), path)

            check_header(path, swath=True)

            hashes[name] = digest(path)

        counts[product] = len(expected)

        print("POST_SWATH_PRODUCT_PASS",
              cycle, product, len(expected))

    report = {
        "cycle": cycle,
        "counts": counts,
        "files": sum(counts.values()),
        "sha256": hashes,
    }

    (root / "swath_inventory.json").write_text(
        json.dumps(report, indent=2) + "\n"
    )

    print("POST_SWATH_INVENTORY_PASS",
          cycle, report["files"])


def sync_directory(directory):
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)

    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def verify_publication_file(path, checksum):
    require(
        path.is_file() and not path.is_symlink(),
        f"Invalid publication file: {path}",
    )

    check_header(path, swath=True)

    require(
        digest(path) == checksum,
        f"Publication checksum mismatch: {path}",
    )


def install_publication_file(source, destination, checksum):
    import shutil
    import tempfile

    with tempfile.TemporaryDirectory(
        prefix=".swath_stage.",
        dir=destination.parent,
    ) as directory:

        staged = Path(directory) / destination.name

        shutil.copyfile(source, staged)

        os.chmod(staged, 0o664)

        with staged.open("rb") as stream:
            os.fsync(stream.fileno())

        verify_publication_file(staged, checksum)

        # Atomic installation without overwriting.
        os.link(staged, destination)

        sync_directory(destination.parent)

    verify_publication_file(destination, checksum)


def publish(cycle, root):
    import fcntl
    import tempfile

    rel = Path(cycle[:8]) / "summary_files" / cycle[8:]

    base = Path(os.environ["POST_COM_DIR"])

    require(base.is_absolute(), base)

    destination = (base / rel).resolve()
    source = root / "POST" / rel

    require(destination.is_dir(), destination)
    require(source.is_dir(), source)

    require(
        source.resolve() != destination,
        "Source and destination must differ",
    )

    inputs_path = root / "swath_inputs.json"
    inventory_path = root / "swath_inventory.json"

    for path in (inputs_path, inventory_path):
        require(
            path.is_file() and not path.is_symlink(),
            path,
        )

    inputs_hash = digest(inputs_path)
    inventory_hash = digest(inventory_path)

    inputs = json.loads(inputs_path.read_text())
    report = json.loads(inventory_path.read_text())

    require(inputs["cycle"] == cycle, inputs_path)
    require(report["cycle"] == cycle, inventory_path)

    require(
        Path(inputs["source"]).resolve() == destination,
        "Publication destination differs from summary source",
    )

    expected = {
        product: product_names(cycle, product)
        for product in ("SWT", "30M", "60M")
    }

    counts = {
        product: len(names)
        for product, names in expected.items()
    }

    names = set().union(*expected.values())

    hashes = report["sha256"]

    require(report["counts"] == counts, inventory_path)
    require(report["files"] == len(names), inventory_path)
    require(set(hashes) == names, inventory_path)

    summary_path = destination / "summary_complete.json"
    complete_path = destination / "swath_complete.json"

    lock_path = destination / ".swath_publish.lock"

    def exists(path):
        return path.exists() or path.is_symlink()

    def validate_original_summary():
        require(
            summary_path.is_file()
            and not summary_path.is_symlink(),
            summary_path,
        )

        require(
            digest(summary_path)
            == inputs["summary_receipt_sha256"],
            "Original summary receipt changed",
        )

        receipt = validate_summary(cycle, destination)

        require(
            receipt["sha256"] == inputs["summary_sha256"],
            "Original ALL provenance mismatch",
        )

        require(
            digest(summary_path)
            == inputs["summary_receipt_sha256"],
            "Summary receipt changed during verification",
        )

    def validate_receipts():
        require(
            digest(inputs_path) == inputs_hash,
            "Swath input receipt changed",
        )

        require(
            digest(inventory_path) == inventory_hash,
            "Swath inventory receipt changed",
        )

    def validate_destination(complete=False):
        for product, expected_names in expected.items():
            actual = {
                p.name
                for p in destination.glob(
                    f"wofs_{product}_*.nc"
                )
            }

            require(
                actual.issubset(expected_names),
                ("Unexpected destination files",
                 sorted(actual - expected_names)),
            )

            if complete:
                require(actual == expected_names, product)

            for name in sorted(actual):
                verify_publication_file(
                    destination / name,
                    hashes[name],
                )

    completion = {
        "cycle": cycle,
        "post_pin": built_post_commit(),
        "source": str(root.resolve()),
        "counts": counts,
        "files": len(names),
        "sha256": hashes,
        "summary_receipt_sha256":
            inputs["summary_receipt_sha256"],
        "summary_sha256": inputs["summary_sha256"],
        "swath_inventory_sha256": inventory_hash,
        "status": "PASS",
    }

    # Keep the lock inode persistent across invocations.
    # Never unlink the lock file after releasing it.
    lock_fd = os.open(
        lock_path,
        os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW,
        0o664,
    )

    with os.fdopen(lock_fd, "r+b") as lock:

        try:
            fcntl.flock(
                lock,
                fcntl.LOCK_EX | fcntl.LOCK_NB,
            )
        except BlockingIOError as exc:
            raise RuntimeError(
                f"Publication already active: {cycle}"
            ) from exc

        print("POST_SWATH_PUBLICATION_LOCK_PASS", cycle)

        validate_original_summary()

        for product, expected_names in expected.items():
            inventory(source, product, expected_names)

        for name in sorted(names):
            verify_publication_file(
                source / name,
                hashes[name],
            )

        validate_receipts()

        print("POST_SWATH_PUBLICATION_SOURCE_PASS",
              cycle, len(names))

        # Detect every existing conflict before installing
        # any missing destination file.
        validate_destination()

        print("POST_SWATH_PUBLICATION_PREFLIGHT_PASS",
              cycle)

        if exists(complete_path):

            require(
                complete_path.is_file()
                and not complete_path.is_symlink(),
                complete_path,
            )

            existing = json.loads(
                complete_path.read_text()
            )

            # Allow equivalent products from another
            # validated run without rewriting provenance.
            for key in (
                "cycle",
                "post_pin",
                "counts",
                "files",
                "sha256",
                "summary_receipt_sha256",
                "summary_sha256",
                "status",
            ):
                require(
                    existing.get(key) == completion[key],
                    ("Completion receipt mismatch", key),
                )

            validate_destination(complete=True)
            validate_original_summary()
            validate_receipts()

            print("POST_SWATH_PUBLICATION_NOOP_PASS",
                  cycle, len(names))

            print("POST_SWATH_PUBLICATION_PASS",
                  cycle, len(names))

            return

        installed = 0
        reused = 0

        for name in sorted(names):
            target = destination / name

            if exists(target):
                verify_publication_file(
                    target, hashes[name]
                )

                reused += 1
                continue

            install_publication_file(
                source / name,
                target,
                hashes[name],
            )

            installed += 1

        validate_destination(complete=True)
        validate_original_summary()
        validate_receipts()

        require(installed + reused == len(names), cycle)

        print("POST_SWATH_PUBLICATION_FILES_PASS",
              cycle, installed, reused)

        # Install the completion receipt last.
        with tempfile.TemporaryDirectory(
            prefix=".swath_receipt.",
            dir=destination,
        ) as directory:

            staged = Path(directory) / complete_path.name

            with staged.open("w") as stream:
                json.dump(completion, stream, indent=2)
                stream.write("\n")
                stream.flush()
                os.fchmod(stream.fileno(), 0o664)
                os.fsync(stream.fileno())

            os.link(staged, complete_path)

            sync_directory(destination)

        require(
            json.loads(complete_path.read_text())
            == completion,
            complete_path,
        )

        print("POST_SWATH_PUBLICATION_RECEIPT_PASS",
              cycle)

        print("POST_SWATH_PUBLICATION_PASS",
              cycle, len(names))


if __name__ == "__main__":
    phase, cycle, directory = sys.argv[1:]

    root = Path(directory).resolve()

    {"prepare": prepare, "check": check, "publish": publish}[phase](
        cycle, root
    )
