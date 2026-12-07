<img src="assets/brand/naksha-logo-256.png" alt="Naksha AI crest" width="80" height="80">

# Naksha AI

**A multilingual heritage walking guide for India, with an Android app for visitors and a web register for the people who document each site.** Visitors can open a tour from a signboard, follow a route and hear the story of each stop. Contributors can turn local knowledge into a public guide with a stable address and a printable QR plaque. [Open the Heritage Register](https://naksha-ai-register.web.app)

[Run locally](#run-locally) · [Architecture](#architecture) · [Publish a site](#register-and-review-workflow) · [Build an offline tour](#offline-content-pipeline) · [Verify a change](#verification)

## Problem statement

A visitor arriving at a monument needs to know where to begin, what to look at and how to reach the next stop. A static sign can identify a building, but has limited room for translations or a walking route. A web search requires connectivity and may describe the whole site when the visitor is standing in front of one particular feature.

Naksha associates each stop with coordinates, an order on the walk, short passages that can be read aloud, and questions specific to that location. The Android app keeps tour content on the device. The register gives contributors and reviewers a way to maintain the public record behind a signboard as the guide evolves.

## Explore the project

| Audience | Where to start | What you can do |
| --- | --- | --- |
| Visitor | Android home, scanner or a public site link | Browse heritage sites, choose a tour, follow numbered stops, listen, ask a question and share a visit summary. No visitor account is required. |
| Contributor | Web register → sign in → dashboard | Create a draft, place the site and stops on a map, add visitor information and attributed images, submit for review and respond to feedback. |
| Reviewer | Web register → admin dashboard | Inspect a submission, revise the record, request changes, reject, publish or withdraw a listing. |
| Content maintainer | Seed manifests and Python tools | Validate a walking route, prepare narration and permitted map assets, and package a versioned offline download. |

### Content included in the repository

| Bundled Tamil Nadu tour | City | Walking stops | Site ID |
| --- | --- | ---: | --- |
| Meenakshi Amman Temple | Madurai | 6 | `meenakshi-temple-madurai` |
| Brihadeeswara Temple | Thanjavur | 7 | `brihadeeswara-temple-thanjavur` |
| Shore Temple | Mahabalipuram | 6 | `shore-temple-mahabalipuram` |

The three manifests describe **19 stops** and declare English, Hindi and Tamil content. Another 18 curated entries extend discovery across India. A discovery entry can appear on the home screen without a complete walking pack. Live register records and nearby search results can extend what a visitor sees. [Seed manifests](assets/seed/sites) · [Pack catalogue](assets/catalogue.json) · [India catalogue](assets/india_heritage_catalog.json)

The app ships interface dictionaries for Bengali, English, French, German, Gujarati, Hindi, Kannada, Malayalam, Marathi, Punjabi, Tamil and Telugu. Missing interface strings use English. Each tour carries its own translations, and spoken-language availability also depends on downloaded recordings and voices installed on the device. [Interface dictionaries](assets/i18n) · [String lookup](lib/l10n/strings.dart)

## Architecture

The Android app reads tour data locally and can request additional material over the network. The register runs as a browser client on Firebase Hosting. Firestore rules enforce who can change a record. Both clients use the approved site's slug to resolve a public guide.

```mermaid
flowchart LR
    subgraph Android["Visitor · Android"]
        App["Flutter screens and Riverpod"]
        Local[("SQLite")]
        Files["Installed packs and tile cache"]
        App <--> Local
        App <--> Files
    end
    Seed["Bundled catalogues and tours"] --> Local
    Tools["Python content tools"] --> Zip["Versioned ZIP on static host"]
    Zip --> Files
    subgraph Register["Contributor and reviewer · browser"]
        Web["React register on Firebase Hosting"]
    end
    Web --> Auth["Firebase Authentication"]
    Web -->|Authenticated writes| Rules["Firestore security rules"]
    Rules --> Records[("Submissions, slug reservations and audit log")]
    Rules --> Public[("Approved sites")]
    Public -->|Public lookup| Web
    Public -->|Firestore REST| App
    App --> Online["Nearby discovery, map tiles and optional Gemini"]
```

### Technology stack

| Layer | Technologies | Responsibility |
| --- | --- | --- |
| Android interface | Flutter, Dart, Material 3, Riverpod, go_router | Screens, navigation, state and accessible display preferences |
| Local content | SQLite via sqflite, path_provider, Dio, archive, connectivity_plus | Tour queries, preferences, downloads, extraction and pack storage |
| Maps and entry | flutter_map, latlong2, geolocator, geocoding, mobile_scanner | Map rendering, foreground proximity, discovery and signboard scanning |
| Voice and playback | just_audio, audio_session, flutter_tts, speech_to_text, record | Narration, audio focus, device speech and microphone input |
| Web register | React 18, TypeScript, Vite 6, React Router, Leaflet, qrcode | Contributor forms, map editing, public pages and printable plaques |
| Hosted services | Firebase Authentication, Cloud Firestore, Firebase Hosting | Accounts, access control, review records and routing to the web app |
| Content production | Python, Wikipedia, OpenStreetMap/Overpass, Edge TTS | Source discovery, optional speech synthesis, tile preparation and ZIP packaging |

The Flutter and web dependency manifests define the supported versions. The shared identity uses the Naksha crest, DM Sans and Newsreader. [Flutter manifest](pubspec.yaml) · [Web manifest](web_register/package.json) · [Brand assets](assets/brand) · [Fonts](assets/fonts)

### Repository map

| Path | What lives here |
| --- | --- |
| [lib/main.dart](lib/main.dart) and [lib/app.dart](lib/app.dart) | App bootstrap, local initialization, providers and navigation |
| [lib/features](lib/features) | Onboarding, discovery, scanner, map, place details, narrator, Q&A, settings and packs |
| [lib/core](lib/core) and [lib/l10n](lib/l10n) | Shared theme, motion, identity, platform constants and language lookup |
| [lib/data](lib/data) | Models, SQLite schema, catalogue repository and seed import |
| [lib/services](lib/services) | Discovery, public register lookup, location, maps, voice, playback and pack management |
| [web_register/src](web_register/src) | Browser routes, pages, reusable components, moderation and Firebase client integration |
| [assets](assets) and [data](data) | Runtime tour data, catalogues, images, fonts and source material |
| [tools](tools) and [test](test) | Content utilities and Flutter regression tests |
| [android](android) | Gradle project, launcher resources, permissions and deep-link intent filters |
| [firebase.json](firebase.json), [firestore.rules](firestore.rules) and [firestore.indexes.json](firestore.indexes.json) | Hosting target, access rules and query indexes |

## Visitor workflow

1. **Choose a starting point.** Complete onboarding, browse the catalogue, scan a Naksha QR code or use foreground location to find nearby sites. Online discovery can supplement the catalogue using Wikipedia and Overpass.
2. **Walk the route.** Open the site map and select a numbered point of interest (POI). A location update can trigger the nearby stop. The default trigger radius is 25 m with a 40 m accuracy gate and a 20-second cooldown. A visitor can tap a pin when the GPS fix is weak.
3. **Listen or read.** The narrator advances through captioned segments and offers playback speed controls. It tries a recording in the selected language, then device speech in that language, then an English recording and finally English device speech.
4. **Ask about the stop.** Type or speak a question. The app evaluates curated answers and structured site facts locally. With Gemini configured, an eligible question can also receive a generated answer using site and stop context. Next-stop navigation uses the local route.
5. **Continue or finish.** Visit history and preferences persist on the device. A visitor can share a tour summary or manage offline downloads and storage from Settings.

| Connection state | What the visitor can expect |
| --- | --- |
| First launch offline | Bundled guides, stop text and curated Q&A are available after local initialization. Device narration needs an installed voice if the pack has no recording. |
| Returning offline | Installed packs and previously cached tiles remain available. An uncached map area can have an empty basemap while its stored route pins remain usable. |
| Online | The app can fetch published records, nearby landmarks, tiles and available pack updates. Configured Gemini features also require a connection. |

**Tour entry points.** The scanner recognizes a supported public URL, `naksha://site/<siteId>` or a bare kebab-case site ID. For a quick local walkthrough, select Shore Temple from the scanner’s demo list. Printed web plaques use `/s/<slug>` so a browser can display the published record and offer an app link. [QR parser](lib/features/scanner/qr_parser.dart) · [Android intent filters](android/app/src/main/AndroidManifest.xml)

## Register and review workflow

```mermaid
stateDiagram-v2
    [*] --> Draft
    Draft --> Pending: Contributor submits
    Pending --> ChangesRequested: Reviewer returns feedback
    ChangesRequested --> Pending: Contributor revises and submits
    Pending --> Rejected: Reviewer declines
    Pending --> Approved: Reviewer publishes
    Approved --> Approved: Reviewer publishes an edit
    Approved --> Rejected: Reviewer unpublishes
```

1. A contributor signs in with email/password or Google. The submission includes a slug, descriptive and visitor information, coordinates, images and credits. Ordered POIs can carry translated names and narration segments. A separate Q&A list belongs to the submission.
2. The reviewer checks the sources, walking order, coordinates, translations and image rights. Feedback and status appear in the contributor's dashboard.
3. Approval writes the submission update, versioned public record and audit event in one Firestore batch. The public page and mobile registry reader can then resolve the slug. The register can generate a QR plaque for print, SVG or PNG export.
4. Unpublishing removes the public record and records the decision. Existing offline copies have their own lifecycle. To distribute recordings or offline map tiles, follow the pack workflow below.

| Web route | Purpose |
| --- | --- |
| `/` and `/auth` | Register landing page and sign-in |
| `/dashboard` | Contributor's submissions and review status |
| `/submit` and `/submit/:id` | Create or edit a submission |
| `/admin` | Restricted review, publication and audit tools |
| `/s/:slug` | Public reader and Android handoff for an approved site |

**Data ownership.** SQLite holds `sites`, `pois`, `segments`, `qa`, `packs`, `visits`, `settings` and `qa_misses`. Firestore holds `users`, `admins`, `slug_registry`, `submissions`, `approved_sites` and `audit_logs`. Contributor identities and review operations belong to the register. The Android visitor flow reads the public collection without requiring a contributor account. Treat every field copied to `approved_sites` as public, including any review metadata written by the publication service. [SQLite schema](lib/data/db.dart) · [Register operations](web_register/src/services/registryApi.ts) · [Firestore rules](firestore.rules)

## Run locally

Commands below start at the repository root unless a step changes directories. The Android app and web register run independently.

### Android guide

Install Flutter with a Dart SDK compatible with `^3.8.1`, Android SDK Platform 36 and the Android build tools. The project pins NDK `27.0.12077973`. Connect a device or emulator running Android 10 (API 29) or later. A physical device is helpful for testing camera, voice and GPS behavior. [Android build settings](android/app/build.gradle.kts)

```sh
flutter doctor
flutter pub get
flutter devices
flutter run
```

The bundled guide works without a Gemini key. To enable Gemini for development, enter a key in app settings, or copy [dart_defines.example.json](dart_defines.example.json) to the Git-ignored `dart_defines.json`, set `GEMINI_API_KEY` locally and launch with the following command.

```sh
flutter run --dart-define-from-file=dart_defines.json
```

A key entered on Android uses secure storage. A compile-time key travels with the binary. The register's optional admin drafting tool stores its key in browser local storage. Use a personal development key on a trusted device. Cloud Q&A can send questions and site context to Gemini, and direct-audio features can send microphone audio. Nearby discovery can send coordinates to external providers. Device speech recognition may use its platform network service. [Mobile voice configuration](lib/services/gemini_config.dart) · [Nearby discovery](lib/services/nearby_discovery_service.dart) · [Admin drafting](web_register/src/services/geminiDraft.ts)

### Web register

Install Node.js 22 LTS and npm. From the repository root, run the following and open the local address Vite prints.

```sh
cd web_register
npm ci
npm run dev
```

The checked-in browser configuration points to the project's Firebase backend. For isolated development, configure your own Firebase web app in [firebase.ts](web_register/src/firebase.ts), enable Email/Password and Google sign-in, authorize the development host and create a Firestore database. Apply the repository rules and indexes to that project. Admin access also requires an identity accepted by the rules and the register's role check. Review the configured identities before using your own project. [Firebase configuration](firebase.json) · [Role checks](web_register/src/services/registryApi.ts) · [Firestore authorization](firestore.rules)

If you change the public host or Firebase project, update the Android register origin, approved collection endpoint, accepted link hosts and Android intent filters together. Generate and test a fresh plaque before printing it. [App constants](lib/core/constants.dart) · [Android manifest](android/app/src/main/AndroidManifest.xml)

## Offline content pipeline

A site pack is a versioned ZIP with `pack.json` at its root. The manifest describes the site, supported languages, route order, coordinates, narration, Q&A and source credits. Optional `audio/`, `tiles/` and `images/` directories carry media. The pack catalogue supplies the version and download URL that the app uses. [Example manifest](assets/seed/sites/shore-temple-mahabalipuram/pack.json) · [Pack manager](lib/services/pack_manager.dart)

```mermaid
flowchart LR
    Sources["Source material and field notes"] --> Manifest["Author and review pack.json"]
    Manifest --> Media["Prepare optional audio, images and tiles"]
    Media --> Build["Build versioned ZIP"]
    Build --> Host["Publish ZIP and update catalogue"]
    Host --> Install["Download and install on Android"]
```

1. Gather source material with `tools/fetch_site_facts.py`. Check descriptions, coordinates, fees, hours and photo credits before publication. Some seed coordinates are approximate, and visitor information can change. Record the sources and verify the walk on site.
2. Author the ordered stops and spoken segments in the pack. Produce optional audio with `generate_audio.py`. Use `fetch_tiles.py` only with a tile provider that permits the intended offline distribution.
3. Run a local dry run and build a sample archive from the bundled Shore Temple manifest. These examples use the Python standard library. Install the optional dependencies with `python -m pip install -r tools/requirements.txt` for production steps that need them.

```sh
python tools/generate_audio.py --pack assets/seed/sites/shore-temple-mahabalipuram/pack.json --dry-run
python tools/fetch_tiles.py --pack assets/seed/sites/shore-temple-mahabalipuram/pack.json --dry-run
python tools/build_pack.py --pack-dir assets/seed/sites/shore-temple-mahabalipuram --out-dir build/packs
```

4. Host the resulting `<siteId>-v<version>.zip` at a stable download URL. Publish the matching catalogue metadata and test a download on Android. Building the archive only writes local output. Remote catalogue and ZIP availability depend on the configured host. [Content tool instructions](tools/README.md) · [Catalogue repository](lib/data/catalogue_repo.dart)

## Verification

| Check | Command | What it exercises |
| --- | --- | --- |
| Android static checks | `flutter analyze` | Dart diagnostics and project lints |
| Flutter regression suite | `flutter test` | Seed data, packs, geofencing, discovery, registry mapping, narration fallback, Q&A and screen behavior |
| Web production build | `npm run build` from `web_register/` | TypeScript checking and Vite bundling |
| Web production preview | `npm run preview` from `web_register/` after building | Local inspection of the compiled site |
| Pack preparation | The two `--dry-run` commands above | Narration input and tile coverage planning |

**Field walkthrough.** On a fresh install, open a bundled site in airplane mode, tap a stop and play its narration. Restore connectivity, test a real printed code, then walk between two stops and observe the accuracy indicator. Repeat with microphone and location permissions declined to exercise typed questions and manual pin selection. On an isolated Firebase project, submit a draft as a contributor, request changes as a reviewer, resubmit and publish. Open the public URL in a signed-out browser and scan the exported plaque on Android. [Flutter test suite](test)

## Build and publish

**Android.** Run `flutter build apk --release` from the root. Flutter writes `build/app/outputs/flutter-apk/app-release.apk`. The current Gradle release configuration signs with the debug key. Configure your production signing identity before store distribution, and keep private signing material outside version control. [Release build configuration](android/app/build.gradle.kts)

**Website.** Install and authenticate the Firebase CLI with access to your intended project. Build from `web_register/`, then deploy from the root. Replace `YOUR_PROJECT_ID` with the target ID. The checked-in Firebase alias points to `naksha-ai-register`. Hosting serves `web_register/dist` and rewrites client routes to `index.html` so public QR URLs work on direct navigation. [Hosting configuration](firebase.json) · [Project alias](.firebaserc)

```sh
cd web_register
npm ci
npm run build
cd ..
firebase deploy --only hosting --project YOUR_PROJECT_ID
```

For a new environment or a reviewed access-model change, deploy the Firestore configuration separately with `firebase deploy --only firestore:rules,firestore:indexes --project YOUR_PROJECT_ID`. Choose the target project explicitly so that changes reach the intended environment.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| A printed code opens an unavailable record | Confirm the exact slug and approval status. Open its `/s/<slug>` URL in a signed-out browser and check that the app and plaque use the same host. |
| Route pins appear on a blank map | Check the connection, installed tile coverage and zoom level. Revisit a cached area or install a pack containing the required tiles. |
| Approaching a stop does not start narration | Check foreground location permission, the accuracy estimate, stop radius and cooldown. Tap the numbered stop to continue manually. |
| A language has text but no audible narration | Check the pack recording and the device's installed TTS voice. The narrator can use English fallback audio or speech. |
| A pack fails to download | Check Wi-Fi-only preferences, the catalogue download URL, available storage and whether the URL serves a ZIP with a root manifest. |
| A contributor cannot open the admin page | Check the signed-in identity, the configured Firebase project and its role rules. Ordinary contributor accounts use the dashboard. |

## Contributing and credits

For a tour correction, include the site ID, stop ID where relevant, a source for the correction and attribution for any replacement media. For an app or register change, describe the affected route, steps to reproduce it and how it was verified. Interface changes should be checked at a narrow viewport or with enlarged text. [Engineering decisions](DECISIONS.md) · [Content authoring guide](tools/README.md)

Heritage photos carry individual credits. Maps use OpenStreetMap data and configured tile providers. DM Sans and Newsreader include their SIL Open Font License files. The repository currently has no top-level software license. Check the applicable terms for each asset before redistribution. [Photo credits](assets/images/ATTRIBUTION.md) · [DM Sans license](assets/fonts/DMSans-OFL.txt) · [Newsreader license](assets/fonts/Newsreader-OFL.txt)
