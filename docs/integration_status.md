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
| India-specific emergency response | Run siren plays a local siren and opens the signed-in user's rescue packet, with saved emergency contacts first. The 112 action opens the phone dialer. | Medical details stay in the app. |
| Accessibility-aware rescue intelligence | Shared contract returns 501 | Verified geographic context and consent controls |
| Live journey sharing | Authenticated sharing sessions with consent, caregiver dashboard, foreground GPS, check-ins, SOS updates and link revocation. | Native sharing handles message delivery. Continuous background GPS and automatic SMS or WhatsApp delivery require platform or provider integrations. |
| Accessible facility discovery | Home entry point and typed facility | Member 1 facility search and verified accessibility data |
| Government ecosystem integration | Sugamya Bharat and ABDM/ABHA proposed | Verify access, terms and consent requirements |

## Verification

- Flutter package resolution, localisation generation, static analysis, and five Flutter tests passed. Python source compilation and five API tests passed. An in-memory SQLite check created all five models on the shared metadata.
- The debug APK built with compile SDK 37. Home rendered and reached the live backend on Android API 37. That emulator later reported a system hang during input testing.
- The Android API 33 emulator displayed a successful live backend check and a simulated SOS incident. It showed the microphone permission prompt and the denied-permission explanation. After permission was granted on the emulator, the app reported that the selected en-IN recognition locale was unavailable. Transcription accuracy and audible TTS output still need a physical-device check. Android reported a successful connection to the TTS engine.
- A Windows terminal-scoped Flutter setting resolved the plugin symlink issue for Android development. The build reported a Kotlin plugin migration warning for flutter_tts. Python tests reported a Starlette warning about its HTTPX test adapter.

## Phase 2A authentication and Medical ID

| Workflow | Status |
|---|---|
| Registration, email or mobile login, logout | Integrated with FastAPI. Argon2id hashes passwords. A 24-hour HS256 JWT is backed by a revocable SQLite session. |
| Profile and onboarding | Personal fields and onboarding checkpoints persist in SQLite. Medical disclosure is optional. |
| Personalized Medical ID | Uses the account name, initials, derived age, city, medical fields, accessibility selections and contact availability. Medical information is self-reported. |
| Medical editors and emergency contacts | Medical history, conditions, medications, allergies, accessibility choices and contacts are editable. Contact ownership comes from the session. |
| Sharing and consent | Defaults deny sharing. Changes are audited. The backend filters each preview against current consent. Flutter displays the exact outgoing text and refreshes the packet after confirmation before opening native sharing. Previously shared copies remain with recipients. |
| ABHA | Status is displayed in Medical ID settings. Integration is unavailable. |

Phase 2A uses `account_users`, `account_medical_profiles`, `auth_sessions` and `consent_audit` using the existing engine and declarative base. Medical history, medication and allergy entries, accessibility choices and consent are structured JSON fields on one medical profile per account. The existing contacts table gains relationship, primary flag and timestamp. Its migration preserves rows and reserves legacy owner IDs when creating the account table. Existing orphan contact rows require an explicitly verified owner mapping before exposing them through authenticated APIs.

The GIS pilot profiles use their own IDs and tables. Existing Phase 2A SQLite account tables are renamed on startup so existing accounts and sessions remain available alongside GIS profiles.

The local database is intended for fictional records. SQLite fields are unencrypted at rest. Restrict the database directory to the service account and trusted operators. Release clients require HTTPS for account requests, and the server enforces HTTPS when APP_ENV is production. The credential rate limit is per process. Production adoption requires deployment-level rate limiting, database encryption, access auditing and a security review.

## Voice providers

Profile setup offers Awaaz AI voice and chat consent. The app saves the choice in secure storage for the current account on this device. Users can enable or revoke it in Settings. It applies to Groq transcription, Sarvam speech fallback and Awaaz AI chat. Set `GROQ_API_KEY` for primary transcription and `SARVAM_API_KEY` for fallback in the existing root `.env` or in `backend/.env`. Process environment values take precedence over either file. Flutter TTS uses the device or browser speech engine first. Sarvam synthesis requires the saved consent and runs if the device voice cannot start.

The authenticated `POST /api/voice/transcribe` endpoint accepts bounded 16 kHz mono PCM16 with `X-Voice-Consent: true`. It sends an in-memory WAV to Groq Whisper Large V3 Turbo without a fixed input language. If Groq is unavailable or rate-limited, it tries Sarvam Saaras v4 in codemix mode. Identical recordings from the same account share one in-flight operation per backend process. The transcript and detected language are returned with `Cache-Control: no-store`. Detected language is advisory. `POST /api/voice/synthesize` sends consented text and an explicit en-IN, hi-IN or mr-IN preference to Sarvam Bulbul v3 (shubh) and returns WAV. Both endpoints retain the existing authentication and rate limits. AwaazMap processes raw recordings in memory and excludes transcripts from logs.

`POST /api/voice/interpret` uses deterministic multilingual rules with no LLM. The voice command control opens existing facility, transit, route planning, Medical ID and SOS screens, or repeats a spoken navigation instruction. A voice command opens SOS for manual follow-through. Facility and route screens retain their existing data source and availability. Chrome microphone access requires localhost or HTTPS and the existing allowed CORS origin configuration.

Official API references: [Saaras STT](https://docs.sarvam.ai/api-reference/speech-to-text/transcribe), [Bulbul TTS](https://docs.sarvam.ai/api-reference/text-to-speech/convert).

## Awaaz AI chat

The Home voice chooser opens a microphone-first chat with speech input, typed input, follow-up context and spoken replies. The assistant sends the recent conversation to the authenticated `POST /api/assistant/chat` endpoint using the account's saved voice and chat consent. A short chime marks submitted voice messages and commands. Chat also announces submission through a screen-reader live region. Assistant responses use backend-only `GROQ_API_KEY` and GPT-OSS 20B with browser search. Groq search failures fall back to general guidance with an explicit unverified notice. Returned HTTPS citations are displayed when available, and the official resource directory is separate from per-answer citations. The application does not store the chat history or send saved personal records or GPS automatically. The assistant researches publicly available routes and accessibility information. Verified route segments, live lift status and user location need authoritative data feeds.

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

### Update: city-wide Mumbai coverage
| Area | Status | Notes |
|---|---|---|
| Walking routes | **Greater Mumbai and nearby** | Tiles built by `scripts/build_mumbai.py`; routes up to about 14 km; Bandra fallback graph if tiles are absent |
| Place search and destinations | Mumbai-wide | OSM names and aliases (en/hi/mr aliases are a draft); see `data_sources.md` for what OSM lacks |
| Train, metro, monorail, bus, ferry stops | Mumbai-wide | Accessibility features come from OSM tags; most stops are `unknown` |
| Station features (lifts, ramps, tactile paving, entrances, toilets, stairs, benches, shelters) | Mumbai-wide where OSM has them | Each feature has distance and direction; survey rows marked demo are flagged |
| Timetables | Not available | No Mumbai GTFS feed found |

### Update: public transport journeys and slopes
| Area | Status | Notes |
|---|---|---|
| Journey planning (train, metro, bus) | Working in mapped Mumbai coverage | The bundled OSM snapshot has 582 stations and 133 mapped line variants. Plan a Transit Journey opens the shared directions form in transit mode. The Timings action links to published operator resources. In-app durations are estimates. |
| Accessibility in journeys | Working | From OSM wheelchair tags and nearby lifts or entrances; most stations are `unknown` and the app says so |
| Slope avoidance | Working, estimated | 30 m elevation data; cannot see short steep sections; see `data_sources.md` |
