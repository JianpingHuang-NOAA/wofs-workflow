#!/usr/bin/env python3
"""Regression tests for regional WPS geographic configuration."""

import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = ROOT / "ush/generate_geogrid_namelist.py"
CONFIG = ROOT / "parm/wps/config.yaml"

parser = argparse.ArgumentParser()
parser.add_argument(
    "--domain-config",
    required=True,
    type=Path
)
args, remaining = parser.parse_known_args()

DOMAIN = args.domain_config.resolve()

sys.argv = [sys.argv[0]] + remaining


class TestGeogridConfig(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(
            prefix="wofs_geogrid_test."
        )
        self.addCleanup(self.tmp.cleanup)

        self.work = Path(self.tmp.name)

        self.geo_a = self.work / "geo_a"
        self.geo_b = self.work / "geo_b"

        self.geo_a.mkdir()
        self.geo_b.mkdir()

        self.config = self.work / "config.yaml"
        self.output = self.work / "namelist.wps"

    def run_generator(self, yaml_path=None, override=None):

        config = yaml.safe_load(CONFIG.read_text())

        config["geogrid"]["geog_data_path"] = (
            str(yaml_path)
            if yaml_path is not None else None
        )

        self.config.write_text(
            yaml.safe_dump(config, sort_keys=False)
        )

        env = os.environ.copy()
        env.pop("WPS_GEOG_DATA_PATH", None)

        if override is not None:
            env["WPS_GEOG_DATA_PATH"] = str(override)

        return subprocess.run(
            [
                sys.executable,
                str(GENERATOR),
                "--homewofs", str(ROOT),
                "--domain-config", str(DOMAIN),
                "--wps-config", str(self.config),
                "--output", str(self.output),
            ],
            env=env,
            capture_output=True,
            text=True,
        )

    def assert_generated_path(self, expected):

        text = self.output.read_text()

        match = re.search(
            r"geog_data_path\s*=\s*['\"]([^'\"]+)['\"]",
            text,
            re.IGNORECASE
        )

        self.assertIsNotNone(match)

        self.assertEqual(
            Path(match.group(1)).resolve(),
            expected.resolve()
        )

    def test_environment_override(self):

        result = self.run_generator(
            override=self.geo_a
        )

        self.assertEqual(
            result.returncode, 0, result.stderr
        )

        self.assert_generated_path(self.geo_a)

    def test_yaml_fallback(self):

        result = self.run_generator(
            yaml_path=self.geo_a
        )

        self.assertEqual(
            result.returncode, 0, result.stderr
        )

        self.assert_generated_path(self.geo_a)

    def test_environment_precedence(self):

        result = self.run_generator(
            yaml_path=self.geo_a,
            override=self.geo_b
        )

        self.assertEqual(
            result.returncode, 0, result.stderr
        )

        self.assert_generated_path(self.geo_b)

    def test_missing_configuration(self):

        result = self.run_generator()

        self.assertNotEqual(result.returncode, 0)

        self.assertIn(
            "Set WPS_GEOG_DATA_PATH",
            result.stderr
        )

        self.assertFalse(self.output.exists())

    def test_nonexistent_directory(self):

        missing = self.work / "missing_geog"

        result = self.run_generator(
            yaml_path=self.geo_a,
            override=missing
        )

        self.assertNotEqual(result.returncode, 0)

        self.assertIn(
            str(missing),
            result.stderr
        )

        self.assertFalse(self.output.exists())

    def test_geographic_resolution(self):

        result = self.run_generator(
            override=self.geo_a
        )

        self.assertEqual(
            result.returncode, 0, result.stderr
        )

        self.assertRegex(
            self.output.read_text(),
            r"geog_data_res\s*=\s*"
            r"['\"]modis_lai\+default['\"]"
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
