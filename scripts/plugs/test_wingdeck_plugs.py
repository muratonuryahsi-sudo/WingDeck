"""Tests für die Monatssummen des Steckdosen-Helfers.

Aufruf: python3 scripts/plugs/test_wingdeck_plugs.py   (ohne tinytuya, ohne Steckdosen)
"""
import importlib.util, os, sqlite3, sys, types, unittest
from datetime import datetime

sys.modules.setdefault("tinytuya", types.ModuleType("tinytuya"))
_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "wingdeck-plugs.py")
_spec = importlib.util.spec_from_file_location("wingdeck_plugs", _path)
plugs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(plugs)


class MonthsTest(unittest.TestCase):
    def setUp(self):
        self.conn = sqlite3.connect(":memory:")
        self.conn.execute("CREATE TABLE energy (plug TEXT, hour TEXT, wh REAL, PRIMARY KEY (plug, hour))")

    def add(self, plug, hour, wh):
        plugs.add_energy(self.conn, plug, datetime.strptime(hour, "%Y-%m-%dT%H"), wh)

    def test_leer(self):
        self.assertEqual(plugs.months(self.conn, datetime(2027, 1, 1, 18)), [])

    def test_jahreswechsel_und_summen(self):
        self.add("a", "2026-12-31T22", 1000)
        self.add("b", "2026-12-31T22", 500)
        self.add("a", "2027-01-01T00", 250)
        december, january = plugs.months(self.conn, datetime(2027, 1, 1, 3, 30))
        self.assertEqual(december, {
            "month": "2026-12", "kwh": 1.5, "since": "2026-12-31T22", "days": 1,
            "hours": 1, "possible_hours": 2,
            "plugs": [{"id": "a", "kwh": 1.0}, {"id": "b", "kwh": 0.5}],
        })
        self.assertEqual(january["month"], "2027-01")
        self.assertEqual(january["kwh"], 0.25)
        # Laufender Monat: 0 bis 3 Uhr, die angebrochene Stunde zählt mit.
        self.assertEqual((january["hours"], january["possible_hours"]), (1, 4))

    def test_spaeterer_monat_zaehlt_ab_monatsbeginn(self):
        self.add("a", "2026-12-13T15", 10)
        self.add("a", "2027-01-03T12", 10)
        december, january = plugs.months(self.conn, datetime(2027, 2, 5))
        self.assertEqual(december["possible_hours"], 18 * 24 + 9)
        # Ab dem zweiten Monat lief die Zählung schon: fehlende erste Tage sind eine Lücke.
        self.assertEqual(january["possible_hours"], 31 * 24)


if __name__ == "__main__":
    unittest.main()
