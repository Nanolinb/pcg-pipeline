# /// script
# requires-python = ">=3.12,<3.13"
# dependencies = ["overturemaps==2.2.0", "shapely>=2,<3"]
# ///
"""Run offline; optionally compare a live response with a previous snapshot."""
import json
import sys
from pathlib import Path
from shapely.geometry import LineString, Point
from map_query import blocks_for, ground_road

road = {"subtype":"road", "class":"primary"}
assert ground_road(road)
for tag in ["is_bridge", "is_tunnel"]:
    assert not ground_road(dict(road, road_flags=[{"values":[tag]}]))
assert not ground_road(dict(road, level_rules=[{"value":1}]))
assert not ground_road({"subtype":"rail"})
assert blocks_for([]) == []
grid = [LineString([(x,0),(x,1)]) for x in range(4)]
grid += [LineString([(0,y),(3,y)]) for y in (0,1)]
assert len(blocks_for(grid)) == 3
assert len(blocks_for(grid[1:])) == 2
assert len(blocks_for(grid+[LineString([(0,0),(1,1)])])) == 4
assert len(blocks_for([Point(2,3).buffer(1).boundary])) == 1
if len(sys.argv)==3:
    a,b = (json.loads(Path(path).read_text()) for path in sys.argv[1:])
    assert a["release"]==b["release"]
    assert a["features"]==b["features"] and a["blocks"]==b["blocks"]
    print("REPLAY",a["release"],len(a["features"]),len(b["roads"]),len(b["blocks"]))
print("MAP_QUERY: PASS")
