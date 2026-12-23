# /// script
# requires-python = ">=3.12,<3.13"
# dependencies = ["overturemaps==2.2.0", "shapely>=2,<3"]
# ///
"""Read only the requested bounding box. No project files are sent to the provider."""
import json
import math
import os
import sys
from pathlib import Path

from overturemaps.core import get_latest_release, record_batch_reader
from shapely import box, from_wkb
from shapely.geometry import mapping
from shapely.ops import polygonize, unary_union


def query(lon, lat, width, depth):
    if not (-180 < lon < 180 and -85 < lat < 85 and 20 <= width <= 2000 and 20 <= depth <= 2000):
        raise ValueError("请检查经纬度与查询范围")
    dx, dy = width / (222639 * math.cos(math.radians(lat))), depth / 222639
    extent = box(lon-dx, lat-dy, lon+dx, lat+dy)
    release = get_latest_release()
    roads, features = [], []
    for kind in ["building", "segment"]:
        batches = record_batch_reader(kind, extent.bounds, release, connect_timeout=8, request_timeout=20)
        for batch in batches:
            for item in batch.to_pylist():
                geom = from_wkb(item["geometry"])
                if not geom.is_valid or not geom.intersects(extent):
                    continue
                if kind == "segment":
                    if item.get("subtype") != "road" or item.get("class") in ("footway", "path", "service", "steps"):
                        continue
                    if any(s.get("value") for s in item.get("level_rules") or []):
                        continue
                    if any(set(s.get("values") or []) & {"is_bridge","is_tunnel"} for s in item.get("road_flags") or []):
                        continue
                    roads.append(geom.intersection(extent))
                    continue
                attrs = {k:item[k] for k in ("height","num_floors","roof_shape","roof_height","roof_direction","class") if item.get(k) is not None}
                attrs["source"] = "Overture Maps "+release
                features.append({"type":"Feature","geometry":mapping(geom),"properties":attrs,"id":item["id"]})
    blocks = [mapping(poly)["coordinates"][0] for poly in polygonize(unary_union(roads)) if not poly.interiors]
    return {"type":"FeatureCollection","features":features,"blocks":blocks,"release":release,"source":"https://docs.overturemaps.org/attribution/"}


if __name__ == "__main__":
    output = Path(sys.argv[1])
    try:
        data = query(*map(float,sys.argv[2:]))
    except Exception as exc:
        data = {"error": str(exc)[:250]}
    tmp = output.with_suffix(".tmp")
    tmp.write_text(json.dumps(data,ensure_ascii=False,allow_nan=False),encoding="utf-8")
    os.replace(tmp,output)
