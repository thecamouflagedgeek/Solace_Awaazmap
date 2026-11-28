# Integration status

| Feature | Phase 1 status | Dependencies and remaining work |
|---|---|---|
| Voice-first navigation | Home and device transcription smoke test initialised | Connect confirmed destinations and Member 1 routing |
| Regional voice intelligence | English, Hindi and Marathi UI and locale mapping initialised | Verify installed recognisers and voices. Validate code-mixed samples and official BHASHINI credential and endpoint requirements before integration |
| GIS-based accessible routing | Typed route contract initialised | Member 1 GIS data and route endpoint |
| Indian infrastructure-aware routing | Unknown accessibility preserved in Flutter | Member 1 verified barriers and infrastructure |
| Landmark-based navigation | Landmark and instruction models initialised | Member 1 landmark search and guidance |
| Accessible public transport | Placeholder and transport leg model | Member 1 transport data and routing |
| Medical and accessibility profile | Typed profile and consent models, placeholder screens | Agree on profile schema and implement authenticated profile handling |
| Voice-activated SOS | Manual workflow simulated. Voice intent type initialised | Explicit confirmation and regional command verification |
| India-specific emergency response | 112 configuration reserved. Test mode implemented | Real dialler workflow and any dispatch integrations are proposed and permission-dependent |
| Accessibility-aware rescue intelligence | Shared contract returns 501 | Verified geographic context and consent controls |
| Live journey sharing | Consent validation, contract and inactive HTML page | Authenticated session storage, expiry and revocation |
| Accessible facility discovery | Home entry point and typed facility | Member 1 facility search and verified accessibility data |
| Government ecosystem integration | Sugamya Bharat and ABDM/ABHA proposed | Verify access, terms and consent requirements |

## Verification

- Flutter package resolution, localisation generation, static analysis, and five Flutter tests passed. Python source compilation and five API tests passed. An in-memory SQLite check created all five models on the shared metadata.
- The debug APK built with compile SDK 37. Home rendered and reached the live backend on Android API 37. That emulator later reported a system hang during input testing.
- The Android API 33 emulator displayed a successful live backend check and a simulated SOS incident. It showed the microphone permission prompt and the denied-permission explanation. After permission was granted on the emulator, the app reported that the selected en-IN recognition locale was unavailable. Transcription accuracy and audible TTS output still need a physical-device check. Android reported a successful connection to the TTS engine.
- A Windows terminal-scoped Flutter setting resolved the plugin symlink issue for Android development. The build reported a Kotlin plugin migration warning for flutter_tts. Python tests reported a Starlette warning about its HTTPX test adapter.

## Member 1 backend status (branch `member1-gis-backend`)

| Area | Status | Notes |
|---|---|---|
| OpenStreetMap network | Working | Real extraction, Bandra West station, 700 m radius. See `data_sources.md` for tag coverage |
| Accessible routing and medical constraints | Working | Hard constraints (stairs, width, slope) then A* over adjusted cost; endpoints snap only to reachable nodes |
| Landmarks, facilities, destinations | Working | OSM data; en/hi/mr aliases are a draft needing review |
| Infrastructure survey | **Dummy data only** | 32 rows with `source=demo_sample`, never reported as verified. Replace with the field survey. Priority: the two staircases in `backend/data/processed/survey_priorities.csv` |
| Public transport | Partial | Stops from OSM, accessibility unknown, no timetable. No verified Mumbai GTFS feed found. The importer reads a real feed placed in `backend/data/raw/gtfs/` |
| Rescue packet geography | Helper ready | `services/rescue_geo.py`, not yet wired into Member 2's route |
| Sugamya Bharat, ABDM/ABHA | Not investigated | Proposed only |
| Docker | Working | `docker compose up --build`; first start needs no internet |
