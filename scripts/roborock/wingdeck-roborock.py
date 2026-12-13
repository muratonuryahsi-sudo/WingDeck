#!/usr/bin/env python3
"""WingDeck-Roborock: Saugroboter lokal auslesen und steuern (python-roborock).

Läuft mit dem venv aus ~/.roborock-local/venv. Die Anmeldung liegt in ~/.roborock (chmod 600) und stammt
aus einem einmaligen `roborock login` per E-Mail-Code; nichts davon gehört ins Repository.

Befehle:
  daemon               Status alle 15 s (beim Reinigen alle 5 s), Verbrauchsteile und Verlauf alle 10 min;
                       schreibt roborock-live.json. Wird von WingDeck als Kindprozess gestartet und
                       beendet sich mit der App.
  cmd start|pause|dock Reinigung starten, anhalten oder zurück zur Station; gibt {"ok": true} aus.
  clean [--rooms 1,5] [--mode vac_and_mop] [--fan max] [--water medium] [--route standard] [--repeat 1]
                       Modus und Stärke setzen, dann die gewählten Räume (ohne --rooms: alles) reinigen.
"""
import argparse, asyncio, fcntl, json, logging, os, sys, time

APP_DIR = os.path.expanduser("~/Library/Application Support/WingDeck")
LIVE = os.path.join(APP_DIR, "roborock-live.json")
LOCK = os.path.join(APP_DIR, "roborock-daemon.lock")

IDLE_INTERVAL = 15
ACTIVE_INTERVAL = 5
FULL_INTERVAL = 600
RECORDS = 6

logging.disable(logging.CRITICAL)

from roborock.cli import RoborockContext  # noqa: E402
from roborock.roborock_typing import RoborockCommand  # noqa: E402
from roborock import const  # noqa: E402

# Verbrauchsteile: Attribut, Titel, Lebensdauer (Sekunden bzw. Anzahl), Einheit.
CONSUMABLES = [
    ("main_brush_work_time", "Hauptbürste", const.MAIN_BRUSH_REPLACE_TIME, "s"),
    ("side_brush_work_time", "Seitenbürste", const.SIDE_BRUSH_REPLACE_TIME, "s"),
    ("filter_work_time", "Filter", const.FILTER_REPLACE_TIME, "s"),
    ("sensor_dirty_time", "Sensoren reinigen", const.SENSOR_DIRTY_REPLACE_TIME, "s"),
    ("strainer_work_times", "Sieb der Station", const.STRAINER_REPLACE_TIME, "x"),
]

# Auswahl, die die Seite anbietet; Sonder- und Eigenmodi bleiben in der Roborock-App.
HIDDEN_OPTIONS = {"off", "custom", "customized", "smart_mode"}
CLEANING_MODES = ["vacuum", "vac_and_mop", "mop"]

COMMANDS = {
    "start": RoborockCommand.APP_START,
    "pause": RoborockCommand.APP_PAUSE,
    "dock": RoborockCommand.APP_CHARGE,
}


def write_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, path)


def name_of(value):
    """Enum → Name in Kleinbuchstaben, sonst Wert."""
    if value is None:
        return None
    return getattr(value, "name", value)


async def connect():
    ctx = RoborockContext()
    manager = await ctx.get_device_manager()
    await manager.ensure_device_manager()
    devices = list(manager._devices.values())
    if not devices:
        raise RuntimeError("Kein Roborock im Konto gefunden")
    device = devices[0]
    if device.v1_properties is None:
        raise RuntimeError(f"{device.name} wird nicht unterstützt")
    await device.v1_properties.start()
    return manager, device


async def read_status(v1):
    st = v1.status
    await st.refresh()
    error = st.error_code_name
    return {
        "state": st.state_name,
        "battery": st.battery,
        "clean_time": st.clean_time,
        "clean_area_m2": round((st.clean_area or 0) / 1e6, 1),
        "error": None if error in (None, "none") else error,
        "in_cleaning": bool(st.in_cleaning),
        "in_returning": bool(st.in_returning),
        "dock_state": name_of(getattr(st, "dock_state", None)),
        "mode": st.current_cleaning_mode_name,
        "fan": st.fan_speed_name,
        "water": st.water_mode_name,
        "route": st.mop_route_name,
        "wash_status": st.wash_status,
        "dry_status": st.dry_status,
    }


async def read_full(v1):
    consumables = []
    cons = v1.consumables
    await cons.refresh()
    for attr, title, life, unit in CONSUMABLES:
        used = getattr(cons, attr, None)
        if used is None:
            continue
        consumables.append({"id": attr, "title": title, "used": used, "life": life, "unit": unit})

    summary = v1.clean_summary
    await summary.refresh()
    records = []
    for begin in (summary.records or [])[:RECORDS]:
        try:
            rec = await summary.get_clean_record(begin)
        except Exception:
            continue
        records.append({
            "begin": rec.begin,
            "duration": rec.duration,
            "area_m2": round((rec.area or 0) / 1e6, 1),
            "complete": bool(rec.complete),
            "error": rec.error or 0,
            "type": name_of(rec.clean_type),
        })
    rooms = []
    try:
        await v1.rooms.refresh()
        rooms = [{"id": int(i), "name": getattr(r, "name", str(r))} for i, r in sorted(v1.rooms.room_map.items())]
    except Exception:
        pass
    st = v1.status

    def opts(items):
        return [o.name.lower() for o in items if o.name.lower() not in HIDDEN_OPTIONS]

    options = {
        "modes": [m for m in CLEANING_MODES if m in {getattr(o, "name", str(o)).lower() for o in st.cleaning_mode_options}],
        "fan": opts(st.fan_speed_options),
        "water": opts(st.water_mode_options),
        "route": opts(st.mop_route_options),
    }
    return {
        "rooms": rooms,
        "options": options,
        "consumables": consumables,
        "summary": {
            "count": summary.clean_count,
            "hours": round((summary.clean_time or 0) / 3600, 1),
            "area_m2": round((summary.clean_area or 0) / 1e6),
            "dust_collections": summary.dust_collection_count,
        },
        "records": records,
    }


async def daemon():
    os.makedirs(APP_DIR, exist_ok=True)
    lock = open(LOCK, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("Helfer läuft bereits", file=sys.stderr)
        return 1
    parent = os.getppid()
    manager = device = None
    full = {}
    last_full = 0.0
    while os.getppid() == parent:
        snapshot = {"updated_at": time.time(), "interval": IDLE_INTERVAL}
        try:
            if device is None:
                manager, device = await connect()
                last_full = 0.0
            v1 = device.v1_properties
            status = await read_status(v1)
            if time.time() - last_full > FULL_INTERVAL:
                full = await read_full(v1)
                last_full = time.time()
            snapshot.update({"name": device.name, "model": device.product.model if device.product else None,
                             "status": status, **full, "error": None})
            interval = ACTIVE_INTERVAL if status["in_cleaning"] or status["in_returning"] else IDLE_INTERVAL
        except Exception as err:  # Verbindung verloren: neu verbinden
            snapshot.update({"status": None, **full, "error": f"{type(err).__name__}: {err}"[:200]})
            if manager is not None:
                try:
                    await manager.close()
                except Exception:
                    pass
            manager = device = None
            interval = 30
        snapshot["interval"] = interval
        write_json(LIVE, snapshot)
        await asyncio.sleep(interval)
    if manager is not None:
        await manager.close()
    return 0


async def command(name):
    if name not in COMMANDS:
        print(f"Unbekannter Befehl: {name}", file=sys.stderr)
        return 2
    manager, device = await connect()
    try:
        await device.v1_properties.command.send(COMMANDS[name])
    finally:
        await manager.close()
    print(json.dumps({"ok": True}))
    return 0


def code_of(options, name):
    for option in options:
        if option.name.lower() == name:
            return option.code
    raise ValueError(f"Unbekannte Option: {name}")


async def clean(args):
    manager, device = await connect()
    try:
        v1 = device.v1_properties
        st = v1.status
        await st.refresh()
        send = v1.command.send
        if args.mode:
            await st.set_cleaning_mode(args.mode)
        vacuums = args.mode != "mop"
        mops = args.mode != "vacuum"
        if args.fan and vacuums:
            await send(RoborockCommand.SET_CUSTOM_MODE, [code_of(st.fan_speed_options, args.fan)])
        if args.water and mops:
            await send(RoborockCommand.SET_WATER_BOX_CUSTOM_MODE, [code_of(st.water_mode_options, args.water)])
        if args.route and mops:
            await send(RoborockCommand.SET_MOP_MODE, [code_of(st.mop_route_options, args.route)])
        rooms = [int(r) for r in args.rooms.split(",") if r] if args.rooms else []
        if rooms:
            await send(RoborockCommand.APP_SEGMENT_CLEAN, [{"segments": rooms, "repeat": args.repeat}])
        else:
            await send(RoborockCommand.APP_START)
    finally:
        await manager.close()
    print(json.dumps({"ok": True}))
    return 0


def main(argv):
    if len(argv) >= 2 and argv[1] == "clean":
        parser = argparse.ArgumentParser(prog="wingdeck-roborock.py clean")
        parser.add_argument("--rooms", default="")
        parser.add_argument("--mode", choices=CLEANING_MODES)
        parser.add_argument("--fan")
        parser.add_argument("--water")
        parser.add_argument("--route")
        parser.add_argument("--repeat", type=int, default=1, choices=[1, 2, 3])
        return asyncio.run(clean(parser.parse_args(argv[2:])))
    if len(argv) >= 2 and argv[1] == "daemon":
        return asyncio.run(daemon())
    if len(argv) == 3 and argv[1] == "cmd":
        return asyncio.run(command(argv[2]))
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
