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

## Phase 2A authentication and Medical ID

| Workflow | Status |
|---|---|
| Registration, email or mobile login, logout | Integrated with FastAPI. Argon2id hashes passwords. A 24-hour HS256 JWT is backed by a revocable SQLite session. |
| Profile and onboarding | Personal fields and onboarding checkpoints persist in SQLite. Medical disclosure is optional. |
| Personalized Medical ID | Uses the account name, initials, derived age, city, medical fields, accessibility selections and contact availability. Medical information is self-reported. |
| Medical editors and emergency contacts | Medical history, conditions, medications, allergies, accessibility choices and contacts are editable. Contact ownership comes from the session. |
| Sharing and consent | Defaults deny sharing. Changes are audited. The backend filters each preview against current consent. Flutter displays the exact outgoing text and refreshes the packet after confirmation before opening native sharing. Previously shared copies remain with recipients. |
| ABHA | Status is displayed in Medical ID settings. Integration is unavailable. |

Phase 2A adds `users`, `medical_profiles`, `auth_sessions` and `consent_audit` using the existing engine and declarative base. Medical history, medication and allergy entries, accessibility choices and consent are structured JSON fields on one medical profile per account. The existing contacts table gains relationship, primary flag and timestamp. Its migration preserves rows and reserves legacy owner IDs when creating the account table. Existing orphan contact rows require an explicitly verified owner mapping before exposing them through authenticated APIs.

The local database is intended for fictional records. SQLite fields are unencrypted at rest. Restrict the database directory to the service account and trusted operators. Release clients require HTTPS for account requests, and the server enforces HTTPS when APP_ENV is production. The credential rate limit is per process. Production adoption requires deployment-level rate limiting, database encryption, access auditing and a security review.
