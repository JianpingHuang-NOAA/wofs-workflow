import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ush"))
from forecast_config import resolve, scheduled_cycles

class ForecastTest(unittest.TestCase):
    def setUp(self):
        self.cfg = dict(DA_START_CDATE="202611021500", DA_END_CDATE="202611030300",
                        cycleinterval="15", FCST_SIZE="18", ENS_SIZE="36", ts="15")
    def test_forecast_ensemble_sizes(self):
        for ens, fcst in [(36, 18), (36, 36), (30, 18)]:
            with self.subTest(ensemble=ens, forecast=fcst):
                cfg = dict(self.cfg, ENS_SIZE=str(ens),
                           FCST_SIZE=str(fcst))
                result = resolve(cfg, "202611021700")
                self.assertEqual(result["FCST_SIZE"], str(fcst))
                self.assertEqual(cfg["ENS_SIZE"], str(ens))

    def test_invalid_forecast_ensemble_sizes(self):
        for size in (0, -1, 37):
            with self.subTest(size=size):
                cfg = dict(self.cfg, ENS_SIZE="36",
                           FCST_SIZE=str(size))
                with self.assertRaises(ValueError):
                    resolve(cfg, "202611021700")

    def test_production_schedule(self):
        cycles = scheduled_cycles(self.cfg)

        self.assertEqual(len(cycles), 21)
        self.assertEqual(cycles[0], "202611021700")
        self.assertEqual(cycles[-1], "202611030300")

        self.assertEqual(
            sum(c.endswith("00") for c in cycles), 11
        )

        self.assertEqual(
            sum(c.endswith("30") for c in cycles), 10
        )

    def test_spinup_override(self):
        with self.assertRaises(ValueError):
            resolve(self.cfg, "202611021530")

        result = resolve(
            self.cfg,
            "202611021530",
            development=True
        )

        self.assertEqual(
            result["WRF_END_TIME"],
            "202611021830"
        )

    def test_hour(self):
        self.assertEqual(resolve(self.cfg,"202611022300")["WRF_END_TIME"],"202611030500")
    def test_half_hour(self):
        self.assertEqual(resolve(self.cfg,"202611022330")["WRF_END_TIME"],"202611030230")
    def test_last_cycle(self):
        self.assertEqual(resolve(self.cfg,"202611030300")["WRF_END_TIME"],"202611030900")
    def test_reject_quarter_hour(self):
        with self.assertRaises(ValueError):
            resolve(self.cfg,"202611021515")
    def test_reject_outside(self):
        with self.assertRaises(ValueError):
            resolve(self.cfg,"202611030330")

if __name__=="__main__":
    unittest.main()
