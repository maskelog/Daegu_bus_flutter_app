"""대구 버스 서버 데이터로 번들 정류장 DB(bus_stops.db)를 갱신한다.

사용법:
    python scripts/refresh_bus_stops_db.py [--dry-run] [--snapshot 파일.json]

- 전체 노선(route/search?searchText=)과 노선별 정류장(bs/route)을 받아
  station_id(10자리 bsId)마다 이름, wincId, 위경도, 경유 노선을 모은다.
- 서버에 있는 기존 정류장: 이름, 위경도, route_list, bsId(wincId)를 서버 값으로 바꾼다.
- 서버에만 있는 정류장: 새로 넣는다. wincId가 없거나 겹치면 bsId에 station_id를 넣는다.
  (도착 정보는 station_id로 조회하므로 bsId는 화면 식별용이다.)
- 서버에 없는 기존 정류장: 즐겨찾기 등이 끊기지 않도록 그대로 둔다.
- assets/와 android/app/src/main/assets/의 두 사본을 같은 파일로 맞추고
  PRAGMA user_version을 DB_VERSION으로 올린다. 앱은 user_version이 낮은 설치본을 교체한다.
"""

import argparse
import json
import math
import shutil
import sqlite3
import sys
import time
import urllib.parse
import urllib.request
from collections import Counter
from pathlib import Path

BASE = "https://businfo.daegu.go.kr:8095/dbms_web_api"
ROOT = Path(__file__).resolve().parent.parent
DB_PATHS = [
    ROOT / "assets" / "bus_stops.db",
    ROOT / "android" / "app" / "src" / "main" / "assets" / "bus_stops.db",
]
# Kotlin DatabaseHelper.DATABASE_VERSION, Dart DatabaseHelper.bundledDbVersion과 맞춘다.
DB_VERSION = 5


def fetch_json(path: str):
    req = urllib.request.Request(BASE + path, headers={"User-Agent": "Mozilla/5.0"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=20) as res:
                return json.loads(res.read().decode("utf-8"))
        except Exception:
            if attempt == 2:
                raise
            time.sleep(2)


def collect_server_stops():
    routes = fetch_json("/route/search?searchText=")["body"]
    stops = {}
    for i, route in enumerate(routes, 1):
        data = fetch_json("/bs/route?routeId=" + urllib.parse.quote(route["routeId"]))
        for stop in data.get("body") or []:
            entry = stops.setdefault(
                stop["bsId"],
                {
                    "bsNm": stop.get("bsNm"),
                    "wincId": stop.get("wincId"),
                    "lat": stop.get("lat"),
                    "lng": stop.get("lng"),
                    "routes": [],
                },
            )
            if route["routeNo"] not in entry["routes"]:
                entry["routes"].append(route["routeNo"])
        if i % 50 == 0:
            print(f"  노선 {i}/{len(routes)} 조회, 정류장 {len(stops)}개", flush=True)
        time.sleep(0.2)
    print(f"서버: 노선 {len(routes)}개, 정류장 {len(stops)}개")
    return stops


def distance_m(lat1, lng1, lat2, lng2):
    dy = (lat1 - lat2) * 111320
    dx = (lng1 - lng2) * 111320 * math.cos(math.radians(lat1))
    return math.hypot(dx, dy)


def usable(stop):
    lat, lng, name = stop.get("lat"), stop.get("lng"), (stop.get("bsNm") or "").strip()
    return (
        name
        and isinstance(lat, (int, float))
        and isinstance(lng, (int, float))
        and 34.5 < lat < 37.0
        and 127.5 < lng < 130.0
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--snapshot", help="collect_server_stops 결과를 저장/재사용할 JSON 경로")
    args = parser.parse_args()

    snapshot = Path(args.snapshot) if args.snapshot else None
    if snapshot and snapshot.exists():
        stops = json.loads(snapshot.read_text(encoding="utf-8"))
        stops = stops.get("stops", stops)
        print(f"스냅샷 사용: 정류장 {len(stops)}개")
    else:
        stops = collect_server_stops()
        if snapshot:
            snapshot.write_text(json.dumps(stops, ensure_ascii=False), encoding="utf-8")
    stops = {k: v for k, v in stops.items() if usable(v)}

    src = DB_PATHS[0]
    db = sqlite3.connect(src)
    rows = db.execute(
        "SELECT id, station_id, stop_name, latitude, longitude, bsId, route_list FROM bus_stops"
    ).fetchall()
    known = {r[1]: r for r in rows}
    kept = [r for r in rows if r[1] not in stops]  # 서버에 없는 기존 정류장

    # wincId는 서버 전체에서 한 정류장만 쓰고, 남겨 두는 기존 행과도 겹치지 않을 때만 bsId로 쓴다.
    winc_count = Counter((s.get("wincId") or "").strip() for s in stops.values())
    reserved = {r[5] for r in kept}

    def bs_id_for(station_id, stop, current=None):
        winc = (stop.get("wincId") or "").strip()
        if winc and winc != "0" and winc_count[winc] == 1 and winc not in reserved:
            return winc
        # 기존 정류장은 쓸 수 있는 wincId가 없으면 지금 bsId를 그대로 둔다.
        return current or station_id

    updates, inserts = [], []
    moved = renamed = rerouted = re_ided = 0
    for station_id, stop in stops.items():
        name = stop["bsNm"].strip()
        route_list = ", ".join(sorted(r.strip() for r in stop["routes"] if r.strip()))
        old = known.get(station_id)
        bs_id = bs_id_for(station_id, stop, old[5] if old else None)
        if old is None:
            inserts.append((name, stop["lat"], stop["lng"], bs_id, route_list, station_id))
            continue
        _, _, old_name, old_lat, old_lng, old_bs, old_routes = old
        if distance_m(old_lat or 0, old_lng or 0, stop["lat"], stop["lng"]) >= 0.5:
            moved += 1
        renamed += old_name != name
        rerouted += old_routes != route_list
        re_ided += old_bs != bs_id
        updates.append((name, stop["lat"], stop["lng"], bs_id, route_list, station_id))

    print(
        f"기존 {len(rows)}개: 갱신 {len(updates)}개(좌표 이동 {moved}, 이름 변경 {renamed}, "
        f"노선 변경 {rerouted}, bsId 변경 {re_ided}), 서버에 없어 유지 {len(kept)}개"
    )
    print(f"새 정류장 {len(inserts)}개 (bsId=station_id {sum(1 for i in inserts if i[3] == i[5])}개)")

    if args.dry_run:
        return
    with db:
        # bsId UNIQUE 충돌을 피하려고 갱신 대상의 bsId를 먼저 station_id로 비워 둔다.
        db.executemany(
            "UPDATE bus_stops SET bsId = station_id WHERE station_id = ?",
            [(u[5],) for u in updates],
        )
        db.executemany(
            "UPDATE bus_stops SET stop_name = ?, latitude = ?, longitude = ?, bsId = ?, "
            "route_list = ? WHERE station_id = ?",
            updates,
        )
        db.executemany(
            "INSERT INTO bus_stops (stop_name, latitude, longitude, bsId, route_list, station_id) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            inserts,
        )
        db.execute(f"PRAGMA user_version = {DB_VERSION}")
    db.execute("VACUUM")
    total = db.execute("SELECT COUNT(*) FROM bus_stops").fetchone()[0]
    db.close()
    for dst in DB_PATHS[1:]:
        shutil.copyfile(src, dst)
    print(f"갱신 완료: 정류장 {total}개 →", ", ".join(str(p.relative_to(ROOT)) for p in DB_PATHS))


if __name__ == "__main__":
    sys.exit(main())
