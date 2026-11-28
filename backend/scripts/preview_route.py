"""Render shortest vs accessible route on an HTML map: python scripts/preview_route.py lat1 lon1 lat2 lon2"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import folium
from services import gis_service as gis, routing_service as rs, accessibility_service as acc


def main():
    a = (float(sys.argv[1]), float(sys.argv[2])) if len(sys.argv) > 4 else (19.0563348, 72.8440499)
    b = (float(sys.argv[3]), float(sys.argv[4])) if len(sys.argv) > 4 else (19.0561304, 72.840691)
    g = gis.load_graph()
    r = rs.compute_route(g, a, b, {"step_free": True})
    m = folium.Map(location=a, zoom_start=16)
    cl = rs.get_classified(g)
    for (u, v, k), c in cl.items():
        if c["stairs"]:
            folium.PolyLine([(g.nodes[u]["y"], g.nodes[u]["x"]), (g.nodes[v]["y"], g.nodes[v]["x"])],
                            color="orange", weight=3, tooltip="stairs").add_to(m)
    s = r["comparison"]["shortest"]
    folium.PolyLine([(y, x) for x, y in s["geometry"]["coordinates"]], color="red", weight=5,
                    tooltip=f"Shortest {s['distance_m']} m (stairs={s['stairs_present']})").add_to(m)
    folium.PolyLine([(y, x) for x, y in r["geometry"]["coordinates"]], color="green", weight=5,
                    tooltip=f"Step-free {r['distance_m']} m").add_to(m)
    out = Path(__file__).resolve().parents[1] / "data" / "processed" / "route_preview.html"
    m.save(out)
    print("Saved", out)


if __name__ == "__main__":
    main()
