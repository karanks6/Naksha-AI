# Naksha AI — Build-Time Content Tools (Zero-Cost Pipeline)

These Python 3 utilities prepare verified offline site packs on a developer machine without paid APIs or runtime network keys.

## Optional Setup

```bash
python3 -m pip install -r tools/requirements.txt
```

(`generate_audio.py --dry-run`, `fetch_tiles.py --dry-run`, and `build_pack.py` require only the Python standard library.)

## Workflow for Adding a Heritage Site

1. **Fetch verifiable skeleton facts (Wikipedia REST + Overpass API)**
   ```bash
   python3 tools/fetch_site_facts.py \
     --site-id hampi-vittala \
     --wikipedia-title "Vijaya Vittala Temple" \
     --city Hampi --state Karnataka \
     --out data/drafts/hampi-vittala/pack.json
   ```
2. **Author & review spoken segments + Q&A** (20–35 word segments, no `!`, source citations intact).
3. **Validate & synthesise audio with Edge TTS (build-time only)**
   ```bash
   python3 tools/generate_audio.py --pack assets/seed/sites/meenakshi-temple-madurai/pack.json --dry-run
   python3 tools/generate_audio.py --pack data/drafts/hampi-vittala/pack.json --langs en,hi,ta
   ```
4. **Pre-fetch OSM tiles cleanly (`minZoom..17`)**
   ```bash
   python3 tools/fetch_tiles.py --pack assets/seed/sites/meenakshi-temple-madurai/pack.json --dry-run
   ```
5. **Bundle versioned ZIP archive for static hosting (GitHub raw / Pages)**
   ```bash
   python3 tools/build_pack.py \
     --pack-dir data/drafts/hampi-vittala \
     --out-dir build/packs
   ```
