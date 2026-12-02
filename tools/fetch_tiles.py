#!/usr/bin/env python3
"""
Download polite rate-limited OpenStreetMap tiles for an offline site pack
using the site's `tileBbox` (Sections 18 & 19). Max zoom is capped at 17
by default to keep offline packs lightweight.
"""

from __future__ import annotations

import argparse
import json
import math
import time
import urllib.request
from pathlib import Path

OSM_URL_TEMPLATE = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
USER_AGENT = "NakshaAI-TileBuilder/1.0 (https://naksha.app; offline-heritage-pack)"


def deg2num(lat_deg: float, lon_deg: float, zoom: int) -> tuple[int, int]:
    lat_rad = math.radians(lat_deg)
    n = 2.0**zoom
    xtile = int((lon_deg + 180.0) / 360.0 * n)
    ytile = int((1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n)
    return xtile, ytile


def enumerate_tiles(
    south: float,
    west: float,
    north: float,
    east: float,
    min_zoom: int,
    max_zoom: int,
) -> list[tuple[int, int, int]]:
    tiles: list[tuple[int, int, int]] = []
    for z in range(min_zoom, max_zoom + 1):
        x0, y0 = deg2num(north, west, z)
        x1, y1 = deg2num(south, east, z)
        for x in range(min(x0, x1), max(x0, x1) + 1):
            for y in range(min(y0, y1), max(y0, y1) + 1):
                tiles.append((z, x, y))
    return tiles


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Pre-fetch OSM tiles for a Naksha site pack.")
    parser.add_argument("--pack", required=True, help="Path to site pack.json")
    parser.add_argument("--max-zoom", type=int, default=17, help="Cap max zoom (default 17)")
    parser.add_argument("--delay", type=float, default=0.35, help="Seconds delay between tile requests")
    parser.add_argument("--dry-run", action="store_true", help="Print tile count without fetching")
    args = parser.parse_args(argv)

    pack_path = Path(args.pack)
    pack_data = json.loads(pack_path.read_text(encoding="utf-8"))
    bbox = pack_data.get("tileBbox") or {}
    min_z = int(bbox.get("minZoom", 15))
    max_z = min(int(bbox.get("maxZoom", 17)), args.max_zoom)
    tiles = enumerate_tiles(
        float(bbox["south"]),
        float(bbox["west"]),
        float(bbox["north"]),
        float(bbox["east"]),
        min_z,
        max_z,
    )

    if args.dry_run:
        print(f"[dry-run] {len(tiles)} tiles across zoom {min_z}..{max_z} for {pack_path.parent.name}")
        return 0

    tiles_dir = pack_path.parent / "tiles"
    downloaded = 0
    for z, x, y in tiles:
        dest = tiles_dir / str(z) / str(x) / f"{y}.png"
        if dest.exists() and dest.stat().st_size > 0:
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        url = OSM_URL_TEMPLATE.format(z=z, x=x, y=y)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=15) as resp:
            tmp = dest.with_suffix(".png.tmp")
            tmp.write_bytes(resp.read())
            tmp.replace(dest)
        downloaded += 1
        time.sleep(max(0.25, args.delay))

    print(f"Downloaded {downloaded} new tiles ({len(tiles)} total) into {tiles_dir}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
