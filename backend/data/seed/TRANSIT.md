# Mumbai transit data

`transit.json.gz` is a snapshot of ordered Mumbai public transport route relations and station accessibility tags from OpenStreetMap contributors. It contains 582 stations and 133 line variants for metro, suburban train and bus. The input was the BBBike Bombay OpenStreetMap extract.

- OpenStreetMap attribution and ODbL terms are available at https://www.openstreetmap.org/copyright.
- Rebuild from `backend/` with `python scripts/build_transit.py --bundle` once the extract is at `data/mumbai/mumbai.osm.pbf`. The existing `scripts/build_mumbai.py` pipeline builds the city walking tiles and a local transit graph.
- The server prefers the locally built transit graph when present and uses this snapshot on a clean install.
- Mapped or reported station features are not live equipment availability. The route estimates ride and waiting times from OSM topology. The Timings action links to published operator resources.
