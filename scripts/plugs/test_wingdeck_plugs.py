"""Tests für Monatssummen und Cloud-Abgleich des Steckdosen-Helfers.

Aufruf: python3 scripts/plugs/test_wingdeck_plugs.py   (ohne tinytuya, ohne Steckdosen)
"""
import importlib.util, os, sys, types, unittest
from datetime import datetime

sys.modules.setdefault("tinytuya", types.ModuleType("tinytuya"))
_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "wingdeck-plugs.py")
_spec = importlib.util.spec_from_file_location("wingdeck_plugs", _path)
plugs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(plugs)


class MonthsTest(unittest.TestCase):
    def setUp(self):
        self.conn = plugs.db(":memory:")
        self.addCleanup(self.conn.close)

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

    def test_cloud_fuellt_luecken_und_ersetzt_teilstunden(self):
        self.add("a", "2026-12-28T10", 5)     # nur kurz gemessen
        self.add("a", "2026-12-28T12", 30)    # fehlt in der Cloud
        plugs.store_cloud(self.conn, "a", {"2026-12-28T10": 20, "2026-12-28T11": 25})
        result = plugs.summary(self.conn, "a", datetime(2026, 12, 28, 13))
        self.assertEqual(result["today_kwh"], 0.075)
        self.assertEqual(result["total_kwh"], 0.075)
        self.assertEqual(plugs.months(self.conn, datetime(2026, 12, 28, 13))[0]["hours"], 3)
        # Erneutes Abrufen zählt nicht doppelt, verfallene Meldungen verkleinern nichts.
        plugs.store_cloud(self.conn, "a", {"2026-12-28T10": 20, "2026-12-28T11": 10})
        self.assertEqual(plugs.summary(self.conn, "a", datetime(2026, 12, 28, 13))["total_kwh"], 0.075)

    def test_cloud_nur_vollstaendige_stunden(self):
        def at(hour, minute):
            return datetime(2026, 12, 28, hour, minute).timestamp()

        def log(hour, minute, value):
            return {"event_time": at(hour, minute) * 1000, "value": str(value)}

        logs = [log(9, 50, 1), log(10, 20, 2), log(10, 50, 3), log(11, 10, 4), log(11, 40, 5), log(12, 10, 6)]
        # Beginn 9:30: Stunde 9 ist angeschnitten. Ende 12:20: Stunde 11 kann noch Meldungen bekommen.
        self.assertEqual(plugs.cloud_hours(logs, at(9, 30), at(12, 20)), {"2026-12-28T10": 9.0})

    def test_abbruch_beim_blaettern_liefert_nichts(self):
        class Cloud:
            calls = 0

            def cloudrequest(self, url, query):
                self.calls += 1
                if self.calls == 1:
                    return {"success": True, "result": {"logs": [{}], "has_more": True, "last_row_key": "x"}}
                return {"success": False, "msg": "quota"}

        with self.assertRaises(RuntimeError):
            plugs.fetch_logs(Cloud(), "a", 0, 1)

    def test_blaettern_endet_bei_wiederholten_schluesseln(self):
        class Cloud:
            calls = 0

            def cloudrequest(self, url, query):
                self.calls += 1
                return {"success": True, "result": {"logs": [], "has_more": True, "last_row_key": str(self.calls % 2)}}

        cloud = Cloud()
        with self.assertRaises(RuntimeError):
            plugs.fetch_logs(cloud, "a", 0, 1)
        self.assertEqual(cloud.calls, plugs.CLOUD_PAGES)


if __name__ == "__main__":
    unittest.main()
