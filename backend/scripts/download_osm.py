"""Download the pilot-area pedestrian network from OSM with accessibility tags."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import osmnx as ox
import config

ACCESS_WAY_TAGS = ["wheelchair", "ramp", "ramp:wheelchair", "incline", "surface", "smoothness",
                   "width", "sidewalk", "lit", "crossing", "tactile_paving", "access", "kerb", "handrail"]
ACCESS_NODE_TAGS = ["wheelchair", "kerb", "entrance", "tactile_paving", "crossing", "highway", "elevator"]

ox.settings.useful_tags_way = list(set(ox.settings.useful_tags_way + ACCESS_WAY_TAGS))
ox.settings.useful_tags_node = list(set(ox.settings.useful_tags_node + ACCESS_NODE_TAGS))


def main():
    config.RAW_DIR.mkdir(parents=True, exist_ok=True)
    config.PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
    graph = ox.graph_from_point((config.PILOT_LATITUDE, config.PILOT_LONGITUDE),
                                dist=config.PILOT_RADIUS_M, network_type="walk", simplify=False)
    nodes, edges = ox.graph_to_gdfs(graph)
    ox.save_graphml(graph, config.RAW_GRAPH)
    nodes.to_file(config.PROCESSED_DIR / "nodes.geojson", driver="GeoJSON")
    edges.reset_index().to_file(config.PROCESSED_DIR / "edges.geojson", driver="GeoJSON")
    print(f"Nodes: {len(nodes)}  Edges: {len(edges)}")


if __name__ == "__main__":
    main()
