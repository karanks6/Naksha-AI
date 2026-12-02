# Naksha AI

Multilingual, offline-first, voice-first heritage tour guide for India — **₹0 cost to run**, **zero login**, and **no personal data leaves the device**.

> *"Naksha" means "map" in Hindi. The map is the home screen, not a feature buried in a menu.*

---

## Key Capabilities
- **QR Deep Links & Auto-Site Detection (`S3`, `S2`)**: Scan a site signboard QR (`naksha://site/<siteId>` or `https://naksha.app/s/<siteId>`), use the built-in Demo Codes list, or allow foreground location to detect nearby sites (`<= 600 m`).
- **Offline OSM Map & 25 m GPS Geofencing (`S4`)**: Interactive OpenStreetMap site map locked to zoom `15`–`19` (`© OpenStreetMap contributors`), numbered route pins, cache-first tiles (`packs/` -> `tile_cache/` -> OSM -> transparent offline tile), `25 m` trigger radius, `<= 40 m` accuracy gate, `20 s` global cooldown, `> 30 s` weak-GPS tap-pin fallback, and `Share summary` at tour completion.
- **4-Tier Voice & Audio Engine (`S6`)**:
  1. Pre-generated site-pack or bundled audio (`just_audio`)
  2. On-device TTS (`flutter_tts`) in the chosen language
  3. English audio fallback with explicit on-screen notice
  4. English on-device TTS fallback
  Includes synced live captions, `0.75x / 1.0x / 1.25x` playback speed, and `audio_session` focus/interruption handling.
- **Offline Voice Q&A (`S7`)**: On-device-first `speech_to_text` (`8 s` burst, `1.5 s` pause) + typed input matched locally (`QaEngine`) against POI-scoped & site-level curated Q&A and verified structured metadata across English, Hindi, Tamil, Hinglish, and Tanglish — never inventing unverified history and logging unmatched questions strictly on-device (`qa_misses`).
- **Offline Site Pack Manager (`S8`)**: Downloadable versioned `.zip` packs (`Dio` + `CancelToken` + `archive` staging extraction with Zip-Slip validation), Wi-Fi-only guard (`connectivity_plus`), measured disk storage reporting, and one-tap deletion.
- **Accessibility First (`S1`–`S8`)**: `1.0x–1.6x` text scaling, High Contrast light/dark themes, Reduce Motion mode, `>= 48 dp` / `>= 56 dp` voice CTAs, TalkBack semantics, and `liveRegion` caption & Q&A announcements.

---

## Bundled Seed Sites (Tamil Nadu)
1. **Meenakshi Amman Temple**, Madurai (`meenakshi-temple-madurai`, `9.9195, 78.1193`) — 5 POIs, EN / HI / TA
2. **Brihadeeswara Temple**, Thanjavur (`brihadeeswara-temple-thanjavur`, `10.7828, 79.1318`) — 5 POIs, EN / HI / TA (UNESCO)
3. **Shore Temple**, Mahabalipuram (`shore-temple-mahabalipuram`, `12.6166, 80.1994`) — 5 POIs, EN / HI / TA (UNESCO)

Image attributions & licenses are documented in [assets/images/ATTRIBUTION.md](assets/images/ATTRIBUTION.md).

---

## Zero-Cost Stack & Architecture
- **Mobile**: Flutter 3 + Riverpod 3 + `go_router` + `flutter_map` + `sqflite` + `just_audio` + `audio_session` + `flutter_tts` + `speech_to_text` + `mobile_scanner` + `qr_flutter` + `archive` + `connectivity_plus` + `share_plus`
- **Build-Time Content Tools (`tools/`)**: Python 3 scripts (`fetch_site_facts.py`, `generate_audio.py`, `fetch_tiles.py`, `build_pack.py`) using free Wikipedia/Wikidata/Overpass APIs and build-time-only Edge TTS. See [tools/README.md](tools/README.md).
- **Decisions Log**: See [DECISIONS.md](DECISIONS.md).

---

## Development Setup & Checks

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### Build Release APK (Android 10+ / `minSdk 29`)

```bash
flutter build apk --release
```

### Python Content Pipeline Quick Check

```bash
python3 tools/generate_audio.py --pack assets/seed/sites/meenakshi-temple-madurai/pack.json --dry-run
python3 tools/fetch_tiles.py --pack assets/seed/sites/meenakshi-temple-madurai/pack.json --dry-run
python3 tools/build_pack.py --pack-dir assets/seed/sites/meenakshi-temple-madurai --out-dir build/packs
```

---

## 8-Step Manual Demo Verification Checklist
1. **First Launch (`S1`)**: Pick English, हिन्दी, or தமிழ் -> listen to sample voice -> tap Start.
2. **QR Scan (`S3`)**: From Home (`S2`), tap **Scan site QR** -> open **Demo codes** -> tap *Meenakshi Amman Temple*.
3. **Site Map & Tour (`S4`)**: Tap **Start tour** -> inspect contextual location explanation -> switch between GPS mode and **Tap-pin mode** -> verify zoom bounds (`15–19`), numbered pins, and `© OpenStreetMap contributors`.
4. **Auto & Manual Narration (`S6`)**: Tap pin `1` -> **Listen** -> verify synced captions, speed toggle (`0.75x / 1.0x / 1.25x`), Prev/Next segments, and English fallback banner when a target pack MP3 is absent.
5. **Voice & Typed Q&A (`S7`)**: Tap **Ask a question** -> tap *"Who built this?"*, type *"What are the timings?"*, and submit an out-of-scope query -> verify source attribution and honest `no_match` response.
6. **End Tour & Share (`S4`)**: Tap **End tour** -> verify stop exploration stats, nearby next site card, and **Share summary** action.
7. **Offline Packs (`S8`)**: Open Settings -> **Offline packs** -> check total storage, toggle **Wi-Fi only**, test refresh/download/delete flows.
8. **Accessibility & Privacy (`S8`)**: Open Settings -> test **Extra large** text, **High contrast**, **Reduce motion**, **Questions I couldn't answer**, and **Site QR (demo)**.
