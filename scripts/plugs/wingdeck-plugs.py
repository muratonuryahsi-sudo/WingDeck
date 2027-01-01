#!/usr/bin/env python3
"""WingDeck-Steckdosen: Tuya-Steckdosen (Smart Life) lokal auslesen, schalten und den Verbrauch zählen.

Läuft mit dem venv aus ~/.tuya-local/venv (tinytuya, tuya-device-sharing-sdk).
Schlüssel liegen nur in ~/.tuya-local/devices.json (chmod 600), nie im Repository.

Befehle:
  daemon              alle 10 s abfragen, Verbrauch in SQLite aufsummieren, plugs-live.json schreiben.
                      Wird von WingDeck als Kindprozess gestartet und beendet sich mit der App.
  set <id> on|off     Steckdose schalten, neuen Zustand als JSON ausgeben
  refresh-devices     Namen und Schlüssel aus der Smart-Life-Freigabe neu laden
"""
import fcntl, json, os, sqlite3, sys, time
from datetime import datetime, timedelta

HOME = os.path.expanduser("~")
TUYA_DIR = os.path.join(HOME, ".tuya-local")
DEVICES = os.path.join(TUYA_DIR, "devices.json")
IPS = os.path.join(TUYA_DIR, "ips.json")
APP_DIR = os.path.join(HOME, "Library/Application Support/WingDeck")
LIVE = os.path.join(APP_DIR, "plugs-live.json")
DB = os.path.join(APP_DIR, "plugs.sqlite")
LOCK = os.path.join(APP_DIR, "plugs-daemon.lock")

INTERVAL = 10          # Sekunden zwischen zwei Abfragen
MAX_GAP = 1800         # längere Lücken (Mac schlief) werden nicht hochgerechnet
RESCAN_AFTER = 3       # Fehlversuche, bevor die IP neu gesucht wird
RESCAN_COOLDOWN = 300
VERSION = 3.4

import tinytuya  # noqa: E402  (erst nach den Konstanten, damit --help ohne venv lesbar bleibt)


def load_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json_atomic(path, data, mode=0o644):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, ensure_ascii=False)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def devices():
    return load_json(DEVICES, [])


def scan_ips():
    """Sucht alle Tuya-Geräte im Netz (UDP-Broadcast) und merkt sich ihre IPs."""
    found = tinytuya.deviceScan(verbose=False, maxretry=8, color=False, poll=False, byID=True)
    ips = {dev_id: info.get("ip") for dev_id, info in found.items() if info.get("ip")}
    if ips:
        known = load_json(IPS, {})
        known.update(ips)
        write_json_atomic(IPS, known, 0o600)
    return load_json(IPS, {})


def outlet(dev, ip):
    d = tinytuya.OutletDevice(dev["id"], ip, dev["local_key"], version=VERSION)
    d.set_socketTimeout(4)
    d.set_socketRetryLimit(1)
    return d


def read(dev, ip):
    """Ein Messwert: an, Leistung (W), Spannung (V), Strom (A). Wirft bei Fehlern."""
    result = outlet(dev, ip).status()
    if not isinstance(result, dict) or "dps" not in result:
        raise RuntimeError((result or {}).get("Error", "keine Antwort"))
    dps = result["dps"]
    return {
        "on": bool(dps.get("1")),
        "power_w": dps.get("19", 0) / 10.0,
        "voltage_v": dps.get("20", 0) / 10.0,
        "current_a": dps.get("18", 0) / 1000.0,
    }


# --- Verbrauch ---------------------------------------------------------------

def db():
    conn = sqlite3.connect(DB)
    conn.execute("CREATE TABLE IF NOT EXISTS energy (plug TEXT, hour TEXT, wh REAL, PRIMARY KEY (plug, hour))")
    return conn


def add_energy(conn, plug, when, wh):
    hour = when.strftime("%Y-%m-%dT%H")
    conn.execute(
        "INSERT INTO energy (plug, hour, wh) VALUES (?, ?, ?) "
        "ON CONFLICT(plug, hour) DO UPDATE SET wh = wh + excluded.wh",
        (plug, hour, wh),
    )


def summary(conn, plug, now):
    def kwh(prefix):
        row = conn.execute("SELECT COALESCE(SUM(wh), 0) FROM energy WHERE plug = ? AND hour LIKE ?",
                           (plug, prefix + "%")).fetchone()
        return round(row[0] / 1000.0, 4)

    today = now.strftime("%Y-%m-%d")
    yesterday = (now - timedelta(days=1)).strftime("%Y-%m-%d")
    days = []
    for back in range(29, -1, -1):
        day = (now - timedelta(days=back)).strftime("%Y-%m-%d")
        days.append({"day": day, "kwh": kwh(day)})
    hours = []
    for back in range(23, -1, -1):
        hour = (now - timedelta(hours=back)).strftime("%Y-%m-%dT%H")
        hours.append({"hour": hour, "kwh": kwh(hour)})
    total = conn.execute("SELECT COALESCE(SUM(wh), 0), MIN(hour) FROM energy WHERE plug = ?", (plug,)).fetchone()
    return {
        "today_kwh": kwh(today),
        "yesterday_kwh": kwh(yesterday),
        "month_kwh": kwh(now.strftime("%Y-%m")),
        "total_kwh": round(total[0] / 1000.0, 4),
        "since": total[1],
        "days": days,
        "hours": hours,
    }


def months(conn, now):
    """Alle gezählten Monate, ältester zuerst: Verbrauch gesamt und je Steckdose, dazu die Messabdeckung."""
    shares = {}
    for month, plug, wh in conn.execute(
            "SELECT substr(hour, 1, 7), plug, SUM(wh) FROM energy GROUP BY 1, 2 ORDER BY 1, 3 DESC"):
        shares.setdefault(month, []).append((plug, wh))
    result = []
    for month, since, day_count, hour_count in conn.execute(
            "SELECT substr(hour, 1, 7), MIN(hour), COUNT(DISTINCT substr(hour, 1, 10)), COUNT(DISTINCT hour) "
            "FROM energy GROUP BY 1 ORDER BY 1").fetchall():
        # Im ersten Monat zählt die Zeit ab der ersten Messung, danach ab Monatsbeginn.
        begin = datetime.strptime(since, "%Y-%m-%dT%H") if not result else datetime.strptime(month, "%Y-%m")
        next_month = (datetime.strptime(month, "%Y-%m") + timedelta(days=32)).replace(day=1)
        end = min(next_month, now.replace(minute=0, second=0, microsecond=0) + timedelta(hours=1))
        possible = int((end - begin).total_seconds() // 3600)
        result.append({
            "month": month,
            "kwh": round(sum(wh for _, wh in shares[month]) / 1000.0, 4),
            "since": since,
            "days": day_count,
            "hours": hour_count,
            "possible_hours": max(possible, hour_count),
            "plugs": [{"id": plug, "kwh": round(wh / 1000.0, 4)} for plug, wh in shares[month]],
        })
    return result


# --- Befehle -------------------------------------------------------------------

def daemon():
    os.makedirs(APP_DIR, exist_ok=True)
    lock = open(LOCK, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("läuft bereits", file=sys.stderr)
        return
    parent = os.getppid()
    conn = db()
    ips = load_json(IPS, {})
    last = {}          # plug -> (zeit, leistung)
    failures = {}
    last_scan = 0.0
    if not ips or any(d["id"] not in ips for d in devices()):
        ips = scan_ips()
        last_scan = time.time()

    while True:
        # Mit der App beenden (Elternprozess weg → launchd wird Eltern).
        if os.getppid() != parent:
            return
        started = time.time()
        now = datetime.now()
        plugs = []
        for dev in devices():
            entry = {"id": dev["id"], "name": dev.get("name", dev["id"]).strip(), "online": False}
            ip = ips.get(dev["id"])
            try:
                if not ip:
                    raise RuntimeError("IP unbekannt")
                sample = read(dev, ip)
                entry.update(sample, online=True, ip=ip)
                failures[dev["id"]] = 0
                prev = last.get(dev["id"])
                if prev:
                    dt = started - prev[0]
                    if 0 < dt <= MAX_GAP:
                        add_energy(conn, dev["id"], now, (prev[1] + sample["power_w"]) / 2 * dt / 3600.0)
                last[dev["id"]] = (started, sample["power_w"])
            except Exception as error:  # Steckdose offline, Netzwerk weg, falscher Schlüssel …
                entry["error"] = str(error)[:200]
                last.pop(dev["id"], None)
                failures[dev["id"]] = failures.get(dev["id"], 0) + 1
            entry.update(summary(conn, dev["id"], now))
            plugs.append(entry)
        conn.commit()

        if any(n >= RESCAN_AFTER for n in failures.values()) and time.time() - last_scan > RESCAN_COOLDOWN:
            last_scan = time.time()
            try:
                ips = scan_ips()
            except Exception:
                pass
            failures = {}

        write_json_atomic(LIVE, {"updated_at": time.time(), "interval": INTERVAL, "plugs": plugs,
                                 "months": months(conn, now)})
        time.sleep(max(1.0, INTERVAL - (time.time() - started)))


def set_power(dev_id, state):
    dev = next((d for d in devices() if d["id"] == dev_id), None)
    if dev is None:
        raise SystemExit(f"unbekannte Steckdose {dev_id}")
    ips = load_json(IPS, {})
    ip = ips.get(dev_id) or scan_ips().get(dev_id)
    if not ip:
        raise SystemExit("IP unbekannt")
    plug = outlet(dev, ip)
    result = plug.turn_on() if state == "on" else plug.turn_off()
    if isinstance(result, dict) and "Error" in result:
        raise SystemExit(result["Error"])
    time.sleep(0.5)
    print(json.dumps({"id": dev_id, **read(dev, ip)}))


def refresh_devices():
    from tuya_sharing import Manager
    info = load_json(os.path.join(TUYA_DIR, "auth.json"), None)
    if not info:
        raise SystemExit("keine Smart-Life-Anmeldung (~/.tuya-local/auth.json)")
    token = {k: info[k] for k in ("t", "uid", "expire_time", "access_token", "refresh_token")}
    manager = Manager("HA_3y9q4ak7g4ephrvke", info["user_code"], info["terminal_id"], info["endpoint"], token)
    manager.update_device_cache()
    found = [{"id": d.id, "name": d.name, "local_key": d.local_key, "category": d.category}
             for d in manager.device_map.values() if d.category == "cz"]
    write_json_atomic(DEVICES, found, 0o600)
    print(json.dumps([{"id": d["id"], "name": d["name"]} for d in found], ensure_ascii=False))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["daemon"]:
        daemon()
    elif len(args) == 3 and args[0] == "set" and args[2] in ("on", "off"):
        set_power(args[1], args[2])
    elif args[:1] == ["refresh-devices"]:
        refresh_devices()
    else:
        print(__doc__)
        sys.exit(2)
