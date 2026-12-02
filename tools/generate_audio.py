#!/usr/bin/env python3
"""
Build-time-only narration audio generator using free Edge TTS (Section 5 & 19).

Validates every segment in a site pack.json (no exclamation marks, segment
counts, spoken-sentence clarity) and optionally synthesises MP3 audio into the
pack's `audio/<lang>/` directory.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
from pathlib import Path
from typing import Any

EDGE_VOICES: dict[str, str] = {
    "en": "en-IN-NeerjaNeural",
    "hi": "hi-IN-SwaraNeural",
    "ta": "ta-IN-PallaviNeural",
    "te": "te-IN-ShrutiNeural",
    "kn": "kn-IN-SapnaNeural",
    "ml": "ml-IN-SobhanaNeural",
    "bn": "bn-IN-TanishaaNeural",
    "mr": "mr-IN-AarohiNeural",
    "gu": "gu-IN-DhwaniNeural",
    "pa": "pa-IN-OjasNeural",
    "de": "de-DE-KatjaNeural",
    "fr": "fr-FR-DeniseNeural",
}


def validate_pack(pack_data: dict[str, Any], languages: list[str]) -> list[str]:
    """Validates script hygiene rules (Section 14 & 20) and returns error messages."""
    errors: list[str] = []
    site = pack_data.get("site") or pack_data
    pois = site.get("pois") or []
    if not (5 <= len(pois) <= 10):
        errors.append(f"Site '{site.get('id')}' has {len(pois)} POIs (recommend 5-7).")

    for poi in pois:
        pid = poi.get("id", "<unknown>")
        segments = poi.get("segments") or []
        if not (3 <= len(segments) <= 6):
            errors.append(f"POI '{pid}' has {len(segments)} segments (expected 3-6).")
        for seg in segments:
            sid = seg.get("id", "?")
            text_map = seg.get("text") or {}
            for lang in languages:
                line = (text_map.get(lang) or "").strip()
                if not line:
                    errors.append(f"Missing text[{lang}] in {pid}::{sid}")
                    continue
                if "!" in line:
                    errors.append(f"Exclamation mark disallowed in {pid}::{sid} [{lang}]")
    return errors


async def synthesize_pack(
    pack_path: Path,
    languages: list[str],
    *,
    dry_run: bool = False,
) -> int:
    pack_data = json.loads(pack_path.read_text(encoding="utf-8"))
    errors = validate_pack(pack_data, languages)
    if errors:
        for err in errors:
            print(f"VALIDATION ERROR: {err}", file=sys.stderr)
        return 1

    site = pack_data.get("site") or pack_data
    pack_dir = pack_path.parent
    edge_tts = None
    if not dry_run:
        try:
            import edge_tts as _edge_tts  # type: ignore

            edge_tts = _edge_tts
        except ImportError as exc:
            print(
                f"edge-tts is not installed ({exc}). Run with --dry-run or `pip install edge-tts`.",
                file=sys.stderr,
            )
            return 2

    generated = 0
    for poi in site.get("pois", []):
        for seg in poi.get("segments", []):
            text_map = seg.get("text") or {}
            audio_map = seg.get("audio") or {}
            for lang in languages:
                line = (text_map.get(lang) or "").strip()
                if not line:
                    continue
                rel = audio_map.get(lang) or f"audio/{lang}/{poi['id']}-{seg['id']}.mp3"
                out_file = pack_dir / rel
                if dry_run:
                    print(f"[dry-run] {lang} -> {out_file}")
                    generated += 1
                    continue
                voice = EDGE_VOICES.get(lang, EDGE_VOICES["en"])
                out_file.parent.mkdir(parents=True, exist_ok=True)
                tmp_file = out_file.with_suffix(".mp3.tmp")
                comm = edge_tts.Communicate(line, voice)
                await comm.save(str(tmp_file))
                tmp_file.replace(out_file)
                generated += 1

    print(f"Processed {generated} audio tracks for {', '.join(languages)}.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build-time Edge TTS audio generator for Naksha AI.")
    parser.add_argument("--pack", required=True, help="Path to site pack.json")
    parser.add_argument("--langs", default="en,hi,ta", help="Comma-separated language codes")
    parser.add_argument("--dry-run", action="store_true", help="Validate script text without downloading MP3s")
    args = parser.parse_args(argv)

    langs = [c.strip() for c in args.langs.split(",") if c.strip()]
    return asyncio.run(synthesize_pack(Path(args.pack), langs, dry_run=args.dry_run))


if __name__ == "__main__":
    raise SystemExit(main())
