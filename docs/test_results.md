# Test results (backend, Member 1)

Run: `cd backend && .venv/bin/python -m pytest tests -v` (tests use a temporary copy of the database).

**29 tests, 29 passed, 0 failed** (about 1 s total).

| Area | Tests | What is checked |
|---|---|---|
| Accessibility rules | 6 | stairs excluded when step-free; survey stairs override; wheelchair width hard limit; unknown width is flagged, not assumed OK; slope limit; `wheelchair=no` excluded |
| Routing (synthetic graph) | 4 | step-free avoids stairs while shortest uses them (80 m vs 30 m); unconstrained takes stairs; stairs-only gives a "only via stairs" error; disconnected points give an error |
| API (real Bandra graph) | 3 | health; profile create/get/update/404; route outside pilot = 404; a real Bandra pair where the shortest route has stairs and the step-free route does not; facilities, landmarks, infrastructure, transport |

## Known limitations
- Real-graph routing: 21 of 28 random step-free requests near the station found no route because stairs split the network (see `data_sources.md`).
- 0 of the routed segments are field-verified yet; the survey rows are `demo_sample`.
- Landmark instructions only appear within 40 m of a named OSM feature; sparse away from the station.
- Endpoint snapping can land a few metres away when the nearest node is cut off by a constraint.
- Response times, voice and emergency features have not been measured here.

## Real-graph measurements (Bandra pilot, 28 Nov 2026)
- Random step-free requests within 300 m of the station and >=200 m apart: **35 of 103 found a route; 68 had none** (no step-free connection in the mapped data). Largest endpoint snap: 23 m. Mostly limited by the real split between step-free regions, not by snapping.
- The only 2 staircases that join the large step-free regions are listed in `backend/data/processed/survey_priorities.csv`.
- OSM in the pilot has 0 lifts and 4 entrance nodes. Lifts/ramps must come from the survey.

## With the dummy survey loaded (`demo_sample`, 32 rows)
- Step-free: **93 of 103** random requests found a route (was 35 of 103 without the dummy lift/ramp). Wheelchair profile: 83 of 103.
- Status stays honest: step-free routes report `no_known_barriers`, wheelchair routes `unverified`. Dummy rows are never `verified_for_profile`.
- These numbers describe dummy data and say nothing about real accessibility. Re-measure after the real survey.
