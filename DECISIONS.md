# Engineering Decisions — Naksha AI

This file records design choices made where the specification allowed open options or zero-cost substitutions.

## Phase 0 — Scaffold

1. **Project location (`d:\Project_Ground\Naksha-AI`)**:
   Created the Flutter project directly at the workspace root with package/app name `naksha_ai` and Android application ID `com.naksha.naksha_ai` rather than nesting inside an extra `naksha_ai/` folder, keeping `.agents/` and project files together.
2. **Supporting zero-cost packages alongside Section 8**:
   Added minimal required companion packages implied by Section 8/12/18/21:
   - `latlong2` (coordinate type required by `flutter_map`)
   - `audio_session` (audio ducking and call interruption handling required by Section 8)
   - `archive` (on-device `.zip` pack extraction required by Section 18)
   - `connectivity_plus` ("Download on Wi-Fi only" guard required by Section 12 S8)
   - `path` (safe cross-platform path joining for `sqflite` and `path_provider`)
   - `google_fonts` (`Manrope` typography required by Section 21, configured with `GoogleFonts.config.allowRuntimeFetching = false` so offline startup and widget tests never attempt network font fetches and fall back cleanly to system/Noto Indic fonts).
3. **Riverpod v3 state management (`NotifierProvider`)**:
   Used `flutter_riverpod` v3.3.2 `Notifier` / `NotifierProvider` instead of deprecated legacy `StateProvider`.
4. **Deep link URI normalization in `go_router`**:
   Because `naksha://site/<siteId>` parses `site` as `uri.host` and `/<siteId>` as `uri.path`, `resolveSiteDeepLink` explicitly normalizes both `naksha://site/<siteId>` and `https://naksha.app/s/<siteId>` to `/site/<siteId>`.
5. **Android configuration**:
   Set `minSdk = 29` (Android 10+) and declared only foreground permissions (`ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `RECORD_AUDIO`, `CAMERA`, `INTERNET`, `ACCESS_NETWORK_STATE`, `VIBRATE`, `WAKE_LOCK`) in `AndroidManifest.xml`, omitting background location entirely per Section 23.
6. **Asset directories in Phase 0**:
   Created `assets/catalogue.json`, `assets/i18n/en.json`, and `assets/images/ATTRIBUTION.md` as initial Phase 0 placeholders so `pubspec.yaml` asset paths validate cleanly; `assets/seed/sites/` subdirectories will be registered in `pubspec.yaml` in Phase 1 when the 3 seed site packs are generated.

## Phase 1 — Data Foundation

7. **Seed site facts, legends, and timings/fees (`data/places.json`)**:
   - Historical dates, rulers, dimensions, and monument descriptions for Meenakshi Amman Temple (Q1424358), Brihadeeswara Temple (Q916943), and Shore Temple (Q1144279) were sourced directly from English Wikipedia and Wikidata (`sources` array recorded on every site).
   - Mythological and traditional claims (Meenakshi's birth story in *Thiruvilaiyadal Puranam*, musical pillars acoustics tradition, the earthen-ramp capstone theory at Brihadeeswara, and Mahabalipuram's *Seven Pagodas* story) are explicitly framed as legend/tradition/theory per Section 11 & 30.
   - **Verify before demo:** Temple timings (`05:00-12:30, 16:00-21:30` for Meenakshi; `06:00-12:30, 16:00-20:30` for Brihadeeswara; `06:00-18:00` for Shore Temple) and ASI/temple entry fees (`entryFeeINR`) were not confirmed from live ASI/HR&CE ticketing portals and must be verified before an on-site public demo.
8. **Sub-complex POI coordinates (Section 20)**:
   - Overpass timed out during research and Nominatim returned complex-level centroids (`12.6166, 80.1992` for Shore Temple) rather than individual internal shrines. Sub-complex POI coordinates inside each 600 m site radius were placed using each temple's documented cardinal/axial layout from Wikipedia (e.g., East–West axis of Brihadeeswara's 240 m × 122 m enclosure; concentric Madurai *prakara* placement; Shore Temple orthogonal towers and seashore lawn), spaced 25–90 m apart for reliable 25 m geofencing.
9. **Bundled thumbnails & attributions**:
   - Bundled CC-licensed Wikimedia Commons thumbnails (`assets/images/meenakshi.jpg`, `brihadeeswara.jpg`, `shore_temple.jpg`) with full author and license attributions stored in `assets/images/ATTRIBUTION.md` and `data/places.json`.
10. **Translations for all 3 bundled languages**:
    - Complete `en`, `hi`, and `ta` UI strings (`assets/i18n/{en,hi,ta}.json`) plus complete `en`, `hi`, and `ta` summaries, POI short facts, curated Q&A, and narration segments across all 3 seed sites (exceeding the minimum Phase 1 bar of Site 1 full `hi`/`ta`). Native-script UI stubs (`te`, `kn`, `ml`, `bn`, `mr`, `gu`, `pa`, `de`, `fr`) fall back cleanly to `en.json` for untranslated keys.
11. **Bundled seed vs. pre-generated MP3 audio in Phase 1**:
    - Audio paths are populated for Site 1 POI 1 (`audio/{en,hi,ta}/...`) and `SeedLoader` seeds SQLite synchronously behind the startup progress screen; runtime `flutter_tts` fallback handles segments without MP3 files until `tools/make_audio.py` generates MP3 packs in Phase 7.

## Phase 2 — Home, Onboarding, Scanner & Place Detail

12. **Passive GPS check on Home vs. contextual prompt (Section 23)**:
    - On Home (`S2`), `Geolocator` is queried only if `locationWhenInUse` permission is already granted, avoiding an unsolicited OS permission dialog at cold launch. An explicit `"Near you"` action button explains the reason before prompting if the user wants distance sorting on Home prior to opening a site map.
13. **Shared QR / deep-link parser (`qr_parser.dart`)**:
    - `parseNakshaSiteId` handles `naksha://site/<id>`, `https://naksha.app/s/<id>`, and bare kebab-case IDs (inside the QR scanner only; router deep links disallow bare IDs).
14. **Voice search mic icon deferred cleanly to Phase 6**:
    - Per Section 27 & 30, text search across all site languages, cities, and states is wired in Phase 2 while the Home voice-search mic button is added in Phase 6 alongside `speech_service.dart` so no inert stub buttons ship in Phase 2.


## Phase 3 — Map & Geofencing (`S4`)

15. **Cache-first OSM `TileProvider` (`NakshaTileProvider`) without tile errors offline**:
    - Implemented a custom `flutter_map` `TileProvider` checking downloaded site packs (`packs/<siteId>/tiles/{z}/{x}/{y}.png`) first, then disk `tile_cache/{z}/{x}/{y}.png`, then an HTTP fetch via `Dio` using the spec-compliant `NakshaAI/1.0` `User-Agent`, atomically writing fetched tiles to disk and returning a 1x1 transparent PNG fallback offline so offline panning never triggers decode errors.
16. **Throttled distance readout, `WakelockPlus`, & incremental `Visit` persistence (Sections 17 & 25)**:
    - GPS fixes (`distanceFilter: 5 m`) run immediately through `GeofenceEngine` (`25 m` trigger radius, `<= 40 m` accuracy gate, `20 s` global cooldown, `30 s` weak-GPS fallback to tap-pin manual mode), while on-screen distance text updates throttle to `>= 2 s` unless an arrival or mode transition occurs. `Visit` state persists incrementally on tour start, POI trigger/listen, and completion, and `WakelockPlus` / permission calls degrade cleanly to tap-pin manual mode in headless environments.
17. **Pause/Resume control wired to `TtsService` ahead of Phase 4 audio**:
    - The persistent top-right Pause/Resume control halts/resumes spoken arrival prompts via `TtsService` in Phase 3 until Phase 4 (`NarrationService` + `just_audio`) integrates synchronized segment playback.

## Phase 4 — Audio Engine & Now-Playing (`S6`)

18. **Strict 4-tier Section 7 audio fallback chain (`NarrationController` + `TtsService`)**:
    - Extended `TtsService` with `isLanguageAvailable(...)` and `allowEnglishFallback: false` so `NarrationController` enforces exact Section 7 precedence: (1) chosen-language pre-generated audio file (downloaded pack -> bundled asset), (2a) chosen-language on-device TTS, (2b) English audio file fallback with visible `audio_fallback_note` notice, and (2c) English on-device TTS fallback.
19. **Persistent app-wide narration state & interruption safety (`just_audio` + `audio_session`)**:
    - Kept `narrationProvider` app-scoped so navigating back to S4 continues narration seamlessly while S4's Pause/Resume button controls active narration and S4/S6 **Ask** buttons pause before listening. Configured `AudioSessionConfiguration.speech()` to pause on call interruptions and noisy output disconnects, and decoupled segment generation IDs from pause state so resumed MP3 segments continue auto-advancing cleanly.

## Phase 5 — Offline Packs, Downloader & Content Tools (`S8`)

20. **Atomic staging extraction & Zip-Slip validation (`PackManagerController`)**:
    - Offline pack archives extract via `archive` into `packs/.staging_<siteId>` after normalizing POSIX zip paths and rejecting any absolute, drive-letter, or `..` traversal entries before swapping into `packs/<siteId>` and committing `Site`/`Poi`/`Segment`/`Qa`/`Pack` updates inside a single SQLite transaction via `CatalogueRepo.installSitePack`.
21. **Wi-Fi-only preference & storage accounting (`connectivity_plus` + disk walk)**:
    - Downloads default to `wifi_only = true` persisted in SQLite `settings`, checking `Connectivity.checkConnectivity()` before fetching via cancelable `Dio` downloads (`CancelToken`). S8 shows measured on-disk storage (`packs/` + `tile_cache/`), supports metered override prompts when on cellular data, and keeps Python 3 scripts (`tools/fetch_site_facts.py`, `tools/generate_audio.py`, `tools/fetch_tiles.py`, `tools/build_pack.py`) strictly build-time only.

## Phase 6 — Voice Q&A, Speech-to-Text & Home Voice Search (`S7`, `S2`)

22. **Unicode-safe multi-script normalization (`QaEngine`)**:
    - Normalized Q&A text with `[^\p{L}\p{M}\p{N}\s]` so Indic vowel signs and virama marks (`\p{M}`) in Hindi and Tamil remain intact while punctuation is stripped cleanly. Ranked POI-level curated Q&A ahead of site-level entries, resolved `"what is next"` dynamically from walking order, fell back to verified `Poi.facts` / `Site.timings` metadata, and returned honest `no_match` + on-device `QaMiss` logging for unknown queries.
23. **On-device-first STT bursts with cloud/typed fallbacks (`SpeechService`)**:
    - Wrapped `speech_to_text` (`8 s` listen burst, `1.5 s` silence stop) to check and prefer `onDevice: true` with matched OS locale IDs (`ta-IN`, `hi-IN`, `en-IN`), automatically falling back to standard recognizer mode or typed Q&A input if offline STT packs are absent. Wired the deferred S2 Home voice-search mic icon (`DECISIONS.md` #14) using the same contextual permission flow.

## Phase 7 — Settings, Tour Summary Share, Hardening & Docs (`S8`, `S4`)

24. **Persistent accessibility & arrival preferences (`app.dart`, `main.dart`, `SettingsScreen`)**:
    - Persisted `voice_speed`, `text_scale`, `high_contrast`, `reduced_motion`, `auto_narration`, and `vibration_enabled` in SQLite `settings` and restored them synchronously before `runApp`/`NakshaApp` builds. Wired `tourPreferencesProvider` into `SiteMapScreen._onPoiTriggered` and added a **Share summary** button (`SharePlus.instance.share`) on tour end.
25. **On-device observability & demo helpers (`SettingsScreen`)**:
    - Implemented the `Settings` tab with an on-device privacy badge (`settings_privacy_note`), attribution credits, SQLite `qa_misses` inspector dialog, and a `qr_flutter` `Site QR (demo)` generator rendering `naksha://site/<id>` scannable codes offline.
26. **Android AGP 8.9.1, SDK 36 & NDK 27 release alignment (`pubspec.yaml`, `build.gradle.kts`, `settings.gradle.kts`)**:
    - Pinned `permission_handler: ^12.0.1` (matching Gradle 8.12 / AGP 8.x Kotlin DSL instead of `permission_handler_android` 14.1.1's AGP 9.0.1 syntax), bumped AGP from `8.7.3` to `8.9.1` (required by `androidx.camera:1.6.1` and `androidx.core:1.18.0`), set `compileSdk = 36`, and pinned `ndkVersion = "27.0.12077973"` across all native plugins.
