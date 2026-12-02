#!/usr/bin/env python3
"""
Package a heritage site directory (`pack.json`, `audio/`, `tiles/`, `images/`)
into a versioned offline ZIP archive ready for static hosting (Section 9B & 19).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import zipfile
from pathlib import Path

ALLOWED_SUBDIRS = ("audio", "tiles", "images")


def build_pack_zip(pack_dir: Path, out_dir: Path) -> tuple[Path, float, str]:
    pack_json_path = pack_dir / "pack.json"
    if not pack_json_path.is_file():
        raise FileNotFoundError(f"Missing pack.json in {pack_dir}")

    pack_data = json.loads(pack_json_path.read_text(encoding="utf-8"))
    site_id = pack_data.get("siteId") or (pack_data.get("site") or {}).get("id")
    if not site_id:
        raise ValueError("pack.json missing siteId")
    version = int(pack_data.get("packVersion", 1))

    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / f"{site_id}-v{version}.zip"
    tmp_zip = out_dir / f".{site_id}-v{version}.zip.tmp"

    files_written: list[str] = []
    with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        zf.write(pack_json_path, arcname="pack.json")
        for subdir in ALLOWED_SUBDIRS:
            sub = pack_dir / subdir
            if not sub.is_dir():
                continue
            for file_path in sorted(p for p in sub.rglob("*") if p.is_file()):
                if file_path.name.endswith(".tmp"):
                    continue
                rel = file_path.relative_to(pack_dir).as_posix()
                zf.write(file_path, arcname=rel)
                files_written.append(rel)

    tmp_zip.replace(zip_path)
    zip_bytes = zip_path.stat().st_size
    size_mb = round(max(0.1, zip_bytes / (1024 * 1024)), 2)
    sha256 = hashlib.sha256(zip_path.read_bytes()).hexdigest()
    print(
        f"Built {zip_path.name} ({size_mb} MB, {len(files_written) + 1} files, sha256={sha256[:12]}...)"
    )
    return zip_path, size_mb, sha256


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build a versioned Naksha AI offline site pack zip.")
    parser.add_argument("--pack-dir", required=True, help="Directory containing pack.json + audio/tiles")
    parser.add_argument("--out-dir", required=True, help="Destination directory for <siteId>-v<n>.zip")
    args = parser.parse_args(argv)

    build_pack_zip(Path(args.pack_dir), Path(args.out_dir))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
