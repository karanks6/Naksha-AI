#!/usr/bin/env python3
"""
Fetch zero-cost factual site & POI skeletons from Wikipedia REST API, Wikidata,
and OpenStreetMap Overpass API for author curation (Sections 5, 19, 20).

Never fabricates dates, dynasties, or legends: every generated draft field
includes the exact upstream source URL for human review before bundling.
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

USER_AGENT = "NakshaAI-ContentBuilder/1.0 (https://naksha.app; zero-cost-heritage-guide)"


def _get_json(url: str, *, data: bytes | None = None, timeout: int = 20) -> dict[str, Any]:
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_wikipedia_summary(title: str) -> dict[str, Any]:
    encoded = urllib.parse.quote(title.replace(" ", "_"), safe="")
    url = f"https://en.wikipedia.org/api/rest_v1/page/summary/{encoded}"
    data = _get_json(url)
    return {
        "title": data.get("title", title),
        "extract": data.get("extract", ""),
        "coordinates": data.get("coordinates", {}),
        "canonicalUrl": data.get("content_urls", {})
        .get("desktop", {})
        .get("page", f"https://en.wikipedia.org/wiki/{encoded}"),
        "wikibaseItem": data.get("wikibase_item", ""),
        "thumbnail": data.get("thumbnail", {}).get("source", ""),
    }


def fetch_overpass_pois(lat: float, lng: float, radius_m: int = 350) -> list[dict[str, Any]]:
    query = (
        f"[out:json][timeout:20];"
        f"(node(around:{radius_m},{lat},{lng})[name][historic];"
        f"node(around:{radius_m},{lat},{lng})[name][tourism];"
        f"way(around:{radius_m},{lat},{lng})[name][historic];);"
        f"out center 25;"
    )
    payload = urllib.parse.urlencode({"data": query}).encode("utf-8")
    data = _get_json("https://overpass-api.de/api/interpreter", data=payload)
    results: list[dict[str, Any]] = []
    seen: set[str] = set()
    for elem in data.get("elements", []):
        tags = elem.get("tags", {})
        name = (tags.get("name:en") or tags.get("name") or "").strip()
        if not name or name.lower() in seen:
            continue
        seen.add(name.lower())
        center = elem.get("center") or {}
        elat = elem.get("lat") if elem.get("lat") is not None else center.get("lat")
        elng = elem.get("lon") if elem.get("lon") is not None else center.get("lon")
        if elat is None or elng is None:
            continue
        results.append(
            {
                "name": name,
                "lat": round(float(elat), 6),
                "lng": round(float(elng), 6),
                "osmType": tags.get("historic") or tags.get("tourism") or "poi",
                "wikidata": tags.get("wikidata", ""),
            }
        )
    return results


def build_draft_pack(
    *,
    site_id: str,
    wiki_summary: dict[str, Any],
    osm_pois: list[dict[str, Any]],
    city: str,
    state: str,
    site_type: str,
) -> dict[str, Any]:
    coords = wiki_summary.get("coordinates") or {}
    lat = float(coords.get("lat", 0.0))
    lng = float(coords.get("lon", 0.0))
    sources = [wiki_summary["canonicalUrl"]]
    if wiki_summary.get("wikibaseItem"):
        sources.append(f"https://www.wikidata.org/wiki/{wiki_summary['wikibaseItem']}")

    pois_out = []
    for idx, poi in enumerate(osm_pois[:7], start=1):
        slug = (
            poi["name"]
            .lower()
            .replace(" ", "-")
            .replace("'", "")
            .replace(",", "")
        )
        pois_out.append(
            {
                "id": f"{site_id}-{slug[:28]}",
                "order": idx,
                "name": {"en": poi["name"]},
                "lat": poi["lat"],
                "lng": poi["lng"],
                "triggerRadiusM": 25,
                "durationSec": 60,
                "shortFact": {"en": ""},
                "facts": {"source": wiki_summary["canonicalUrl"]},
                "segments": [],
                "qa": [],
            }
        )

    return {
        "packVersion": 1,
        "siteId": site_id,
        "languages": ["en", "hi", "ta"],
        "tileBbox": {
            "south": round(lat - 0.004, 4),
            "west": round(lng - 0.004, 4),
            "north": round(lat + 0.004, 4),
            "east": round(lng + 0.004, 4),
            "minZoom": 15,
            "maxZoom": 17,
        },
        "files": [],
        "site": {
            "id": site_id,
            "name": {"en": wiki_summary.get("title", site_id)},
            "city": city,
            "state": state,
            "lat": lat,
            "lng": lng,
            "radiusM": 600,
            "type": site_type,
            "unesco": False,
            "timings": "",
            "entryFeeINR": {"indian": 0, "foreigner": 0},
            "bestTimeToVisit": "",
            "durationMin": 60,
            "summary": {"en": wiki_summary.get("extract", "")},
            "thumbnail": "",
            "imageAttribution": "",
            "sources": sources,
            "qa": [],
            "pois": pois_out,
        },
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Fetch zero-cost heritage site draft JSON.")
    parser.add_argument("--site-id", required=True, help="Kebab-case site ID")
    parser.add_argument("--wikipedia-title", required=True, help="English Wikipedia article title")
    parser.add_argument("--city", default="", help="City name")
    parser.add_argument("--state", default="", help="State/UT name")
    parser.add_argument("--type", dest="site_type", default="temple", help="temple|fort|palace|cave")
    parser.add_argument("--radius-m", type=int, default=350, help="Overpass search radius in metres")
    parser.add_argument("--offline-sample", action="store_true", help="Emit skeleton offline without network calls")
    parser.add_argument("--out", required=True, help="Output JSON path")
    args = parser.parse_args(argv)

    if args.offline_sample:
        summary = {
            "title": args.wikipedia_title,
            "extract": "",
            "coordinates": {"lat": 0.0, "lon": 0.0},
            "canonicalUrl": f"https://en.wikipedia.org/wiki/{urllib.parse.quote(args.wikipedia_title.replace(' ', '_'))}",
            "wikibaseItem": "",
        }
        osm_pois: list[dict[str, Any]] = []
    else:
        summary = fetch_wikipedia_summary(args.wikipedia_title)
        coords = summary.get("coordinates") or {}
        if coords.get("lat") is not None and coords.get("lon") is not None:
            osm_pois = fetch_overpass_pois(
                float(coords["lat"]),
                float(coords["lon"]),
                radius_m=args.radius_m,
            )
        else:
            osm_pois = []

    draft = build_draft_pack(
        site_id=args.site_id,
        wiki_summary=summary,
        osm_pois=osm_pois,
        city=args.city,
        state=args.state,
        site_type=args.site_type,
    )
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(draft, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Wrote draft site pack skeleton to {out_path} ({len(draft['site']['pois'])} POIs).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
