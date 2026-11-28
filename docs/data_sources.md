# Data sources and findings (Bandra West station pilot, centre 19.0544, 72.8406, radius 700 m)

Real numbers from `backend/scripts/analyse_data_coverage.py` (see `data_coverage.md`).

- Network: 1,050 nodes, 2,362 edges (osmnx `network_type="walk"`, `simplify=False`).
- **OSM has no `wheelchair` or `width` tags on any edge here** (0 of 2,362); `kerb` 0; `incline` 2.2%; `ramp` 1.4%; `tactile_paving` 0.8%; `surface` 36.4%. 92 edges are `highway=steps` (3.9%). => Wheelchair routes cannot be "verified" from OSM alone; the physical survey is the core contribution.
- **Connectivity finding:** the full network is one connected component, but removing stairs splits it into step-free regions of 681 and 275 nodes plus 37 small fragments. Many point pairs near the station have *no* step-free route in the mapped data. Surveying ramps, lifts and level crossings is what would reconnect them.
- Facilities: 69 (hospital/clinic, pharmacy, toilets, benches/shelters). Named landmarks: 187. Landmarks are sparse away from the station centre, so instructions there fall back to distance + turn only.
- Licence: OSM data (c) OpenStreetMap contributors, ODbL.
