#!/usr/bin/env python3
"""WingDeck-Steckdosen: Tuya-Steckdosen (Smart Life) lokal auslesen, schalten und den Verbrauch zählen.

Läuft mit dem venv aus ~/.tuya-local/venv (tinytuya, tuya-device-sharing-sdk).
Schlüssel liegen nur in ~/.tuya-local/devices.json (chmod 600), nie im Repository.

Liegt in ~/.tuya-local/cloud.json ein Tuya-IoT-Zugang (region, key, secret), werden Stunden nachgeholt, in
denen WingDeck nicht lief. Die Cloud hält die Werte nur 7 Tage.

Befehle:
  daemon              alle 10 s abfragen, Verbrauch in SQLite aufsummieren, plugs-live.json schreiben.
                      Wird von WingDeck als Kindprozess gestartet und beendet sich mit der App.
  sync-cloud          fehlende Stunden der letzten 7 Tage einmal nachholen (macht der daemon selbst alle 6 h)
  set <id> on|off     Steckdose schalten, neuen Zustand als JSON ausgeben
  refresh-devices     Namen und Schlüssel aus der Smart-Life-Freigabe neu laden
"""
import fcntl, json, os, signal, sqlite3, subprocess, sys, threading, time
from datetime import datetime, timedelta

HOME = os.path.expanduser("~")
TUYA_DIR = os.path.join(HOME, ".tuya-local")
DEVICES = os.path.join(TUYA_DIR, "devices.json")
IPS = os.path.join(TUYA_DIR, "ips.json")
CLOUD = os.path.join(TUYA_DIR, "cloud.json")
APP_DIR = os.path.join(HOME, "Library/Application Support/WingDeck")
LIVE = os.path.join(APP_DIR, "plugs-live.json")
DB = os.path.join(APP_DIR, "plugs.sqlite")
LOCK = os.path.join(APP_DIR, "plugs-daemon.lock")

INTERVAL = 10          # Sekunden zwischen zwei Abfragen
MAX_GAP = 1800         # längere Lücken (Mac schlief) werden nicht hochgerechnet
RESCAN_AFTER = 3       # Fehlversuche, bevor die IP neu gesucht wird
RESCAN_COOLDOWN = 300
VERSION = 3.4
CLOUD_DAYS = 7         # so lange hält die Tuya-Cloud die Verbrauchsmeldungen
CLOUD_EVERY = 6 * 3600
CLOUD_TIMEOUT = 180    # tinytuya fragt die Cloud ohne eigenes Zeitlimit ab
CLOUD_PAGES = 100      # je 100 Meldungen, üblich sind 4 Seiten je Steckdose
CLOUD_RETRY = 1800     # nach einem Fehler, z. B. ohne Netz direkt nach dem Aufwachen
REPORT_SPAN = 1800     # eine Meldung deckt etwa die letzten 30 Minuten ab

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

def db(path=None):
    conn = sqlite3.connect(path or DB, timeout=60)
    conn.execute("CREATE TABLE IF NOT EXISTS energy (plug TEXT, hour TEXT, wh REAL, PRIMARY KEY (plug, hour))")
    conn.execute("CREATE TABLE IF NOT EXISTS cloud_energy (plug TEXT, hour TEXT, wh REAL, PRIMARY KEY (plug, hour))")
    # Die Cloud zählt auch ohne WingDeck, deshalb hat ihr Stundenwert Vorrang. Eigene Messwerte bleiben erhalten.
    conn.execute(
        "CREATE VIEW IF NOT EXISTS usage AS SELECT plug, hour, wh FROM cloud_energy UNION ALL "
        "SELECT plug, hour, wh FROM energy AS e WHERE NOT EXISTS "
        "(SELECT 1 FROM cloud_energy AS c WHERE c.plug = e.plug AND c.hour = e.hour)")
    conn.commit()
    return conn


def add_energy(conn, plug, when, wh):
    hour = when.strftime("%Y-%m-%dT%H")
    conn.execute(
        "INSERT INTO energy (plug, hour, wh) VALUES (?, ?, ?) "
        "ON CONFLICT(plug, hour) DO UPDATE SET wh = wh + excluded.wh",
        (plug, hour, wh),
    )


def summary(conn, plug, now):
    by_hour = dict(conn.execute("SELECT hour, wh FROM usage WHERE plug = ?", (plug,)))
    by_day, by_month = {}, {}
    for hour, wh in by_hour.items():
        by_day[hour[:10]] = by_day.get(hour[:10], 0) + wh
        by_month[hour[:7]] = by_month.get(hour[:7], 0) + wh

    def kwh(values, key):
        return round(values.get(key, 0) / 1000.0, 4)

    days = []
    for back in range(29, -1, -1):
        day = (now - timedelta(days=back)).strftime("%Y-%m-%d")
        days.append({"day": day, "kwh": kwh(by_day, day)})
    hours = []
    for back in range(23, -1, -1):
        hour = (now - timedelta(hours=back)).strftime("%Y-%m-%dT%H")
        hours.append({"hour": hour, "kwh": kwh(by_hour, hour)})
    return {
        "today_kwh": kwh(by_day, now.strftime("%Y-%m-%d")),
        "yesterday_kwh": kwh(by_day, (now - timedelta(days=1)).strftime("%Y-%m-%d")),
        "month_kwh": kwh(by_month, now.strftime("%Y-%m")),
        "total_kwh": round(sum(by_hour.values()) / 1000.0, 4),
        "since": min(by_hour, default=None),
        "days": days,
        "hours": hours,
    }


def months(conn, now):
    """Alle gezählten Monate, ältester zuerst: Verbrauch gesamt und je Steckdose, dazu die Messabdeckung."""
    # Eine einzige Abfrage: Zwischen zweien könnte der Cloud-Abgleich einen neuen Monat eintragen.
    grouped = {}
    for plug, hour, wh in conn.execute("SELECT plug, hour, wh FROM usage").fetchall():
        shares, measured = grouped.setdefault(hour[:7], ({}, set()))
        shares[plug] = shares.get(plug, 0) + wh
        measured.add(hour)
    result = []
    for month in sorted(grouped):
        shares, measured = grouped[month]
        since, hour_count = min(measured), len(measured)
        # Im ersten Monat zählt die Zeit ab der ersten Messung, danach ab Monatsbeginn.
        begin = datetime.strptime(since, "%Y-%m-%dT%H") if not result else datetime.strptime(month, "%Y-%m")
        next_month = (datetime.strptime(month, "%Y-%m") + timedelta(days=32)).replace(day=1)
        end = min(next_month, now.replace(minute=0, second=0, microsecond=0) + timedelta(hours=1))
        possible = int((end - begin).total_seconds() // 3600)
        result.append({
            "month": month,
            "kwh": round(sum(shares.values()) / 1000.0, 4),
            "since": since,
            "days": len({hour[:10] for hour in measured}),
            "hours": hour_count,
            "possible_hours": max(possible, hour_count),
            "plugs": [{"id": plug, "kwh": round(wh / 1000.0, 4)} 
                      for plug, wh in sorted(shares.items(), key=lambda item: -item[1])],
        })
    return result


# --- Nachholen aus der Tuya-Cloud ----------------------------------------------

def cloud_hours(logs, start, now):
    """Verbrauchsmeldungen (Wh) zu Stundenwerten; nur Stunden, die vollständig im Zeitraum liegen."""
    hours = {}
    for log in logs:
        # Mitte des gemeldeten Zeitraums, sonst landet die letzte halbe Stunde des Tages im nächsten Tag.
        middle = log["event_time"] / 1000.0 - REPORT_SPAN / 2
        begin = middle - middle % 3600
        if begin >= start and begin + 3600 + REPORT_SPAN <= now:
            hour = datetime.fromtimestamp(begin).strftime("%Y-%m-%dT%H")
            hours[hour] = hours.get(hour, 0) + float(log["value"])
    return hours


def store_cloud(conn, plug, hours):
    # Ältere Meldungen verfallen, verspätete kommen dazu: Der größere Wert ist der vollständigere.
    conn.executemany(
        "INSERT INTO cloud_energy (plug, hour, wh) VALUES (?, ?, ?) "
        "ON CONFLICT(plug, hour) DO UPDATE SET wh = MAX(wh, excluded.wh)",
        [(plug, hour, wh) for hour, wh in hours.items()])


def fetch_logs(cloud, plug, start, now):
    """Alle Meldungen im Zeitraum. Wirft bei Fehlern, damit keine halben Ergebnisse gespeichert werden."""
    logs, last, seen = [], None, set()
    for _ in range(CLOUD_PAGES):
        query = {"codes": "add_ele", "start_time": int(start * 1000), "end_time": int(now * 1000), "size": 100}
        if last:
            query["last_row_key"] = last
        reply = cloud.cloudrequest(f"/v2.0/cloud/thing/{plug}/report-logs", query=query)
        if not isinstance(reply, dict) or not reply.get("success"):
            raise RuntimeError(f"Tuya-Cloud: {(reply or {}).get('msg', 'keine Antwort')}")
        result = reply.get("result") or {}
        logs += result.get("logs") or []
        following = result.get("last_row_key")
        if not result.get("has_more"):
            return logs
        if not following or following in seen:  # wiederholte Seiten würden doppelt zählen
            break
        seen.add(following)
        last = following
    raise RuntimeError("Tuya-Cloud: unvollständige Antwort")


def sync_cloud(conn):
    access = load_json(CLOUD, None)
    if not access:
        return
    cloud = tinytuya.Cloud(apiRegion=access["region"], apiKey=access["key"], apiSecret=access["secret"])
    if cloud.error:
        raise RuntimeError("Tuya-Cloud: Anmeldung fehlgeschlagen")
    now = time.time()
    start = now - CLOUD_DAYS * 86400
    failed = None
    for dev in devices():
        try:
            hours = cloud_hours(fetch_logs(cloud, dev["id"], start, now), start, now)
        except Exception as error:  # eine Steckdose ohne Freigabe hält die anderen nicht auf
            failed = error
            continue
        store_cloud(conn, dev["id"], hours)
        conn.commit()
    if failed:
        raise failed


def sync_cloud_once():
    signal.alarm(CLOUD_TIMEOUT)  # beendet den Prozess, falls eine Verbindung hängt
    conn = db()
    try:
        sync_cloud(conn)
    except Exception as error:
        raise SystemExit(f"{datetime.now():%Y-%m-%d %H:%M} Nachholen fehlgeschlagen: {error}")
    finally:
        conn.close()


def cloud_loop():
    """Startet den Abgleich als eigenen Prozess, damit er die Messung weder aufhält noch hängen bleibt."""
    while True:
        done = subprocess.run([sys.executable, os.path.abspath(__file__), "sync-cloud"])
        time.sleep(CLOUD_EVERY if done.returncode == 0 else CLOUD_RETRY)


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
    threading.Thread(target=cloud_loop, daemon=True).start()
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
    elif args[:1] == ["sync-cloud"]:
        sync_cloud_once()
    elif args[:1] == ["refresh-devices"]:
        refresh_devices()
    else:
        print(__doc__)
        sys.exit(2)
