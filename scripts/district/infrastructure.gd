extends RefCounted
const Site = preload("res://scripts/district/site.gd")
var art
var road: Dictionary
var layers: Dictionary
var style: Dictionary
var doors: Array
var steel: Material
var stripe: Material
var concrete: Material
var deck_root: Node3D
var furniture: Node3D

func _init(materials):
	art = materials

func refresh(parent: Node3D, state: Dictionary, entries: Dictionary):
	var new_style: Dictionary = styles[state.style]
	var dirty: bool = road!=state.road or style!=new_style
	var update_deck: bool = dirty or layers.get("bridge")!=state.layers.bridge or layers.get("height")!=state.layers.height
	var next_doors := []
	for entry in entries.values():
		next_doors.append(Vector2(entry.door.x,entry.door.z))
	var update_props: bool = dirty or doors!=next_doors or layers!=state.layers
	style = new_style
	road = state.road
	layers = state.layers
	doors = next_doors
	steel = art.mat(style.steel)
	stripe = art.mat(style.stripe,.65)
	concrete = art.mat(style.paving,.36)
	if dirty:
		for item in parent.get_children():
			item.free()
		deck_root = Node3D.new()
		furniture = Node3D.new()
		parent.add_child(deck_root)
		parent.add_child(furniture)
		_ground(parent)
	if update_deck:
		for item in deck_root.get_children():
			item.free()
		if layers.bridge:
			_bridge()
	if update_props:
		for item in furniture.get_children():
			item.free()
		if road.kind!="plan":
			_props()

var styles: Dictionary

func _at(t: float, lateral: float, y: float) -> Vector3:
	var p := Site.point(road,t,lateral)
	return Vector3(p.x,y,p.y)

func _ground(root: Node3D):
	var extent := Site.extent(road)
	art.piece(root,Vector3(0,-.565,0),Vector3(extent.x,1,extent.y),art.mat(style.ground,.7))
	if road.kind=="plan":
		return
	var half: float = road.width*.5
	_strip(root,-half,half,-.05,art.mat(style.road,.9))
	for side in [-1,1]:
		_strip(root,side*half+1*side-1,side*half+1*side+1,-.005,concrete)
		_strip(root,side*(half-.32)-.055,side*(half-.32)+.055,-.041,stripe)
	for i in int(road.length/3):
		var t := (i+.5)/int(road.length/3)
		art.piece(root,_at(t,0,-.039),Vector3(1.52,.016,.12),stripe).rotation.y = -Site.axis(road,t).angle()
	for t in [.25,.75]:
		for j in 9:
			art.piece(root,_at(t,(j-4)*road.width*.104,-.035),Vector3(2.2,.012,.34),stripe).rotation.y = -Site.axis(road,t).angle()

# Continuous ribbon, shared boundaries at every cross section including ring seam.
func _strip(root: Node3D,left: float,right: float,y: float,m: Material,elevated := false):
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in Site.STEPS+1:
		var t := float(i)/Site.STEPS
		var h := y+(Site.deck(layers,t) if elevated else 0.0)
		for offset in [left,right]:
			v.append(_at(t,offset,h))
			n.append(Vector3.UP)
			uv.append(Vector2(t*road.length,offset))
		var k := i*2
		if i>0:
			indices.append_array([k-2,k,k+1,k-2,k+1,k-1])
	var mesh := MeshInstance3D.new()
	mesh.mesh = PCGMeshBuildUtil.mesh(v,n,uv,indices)
	mesh.material_override = m
	root.add_child(mesh)

func _bridge():
	var half: float = road.width*.5-1
	_strip(deck_root,-half,half,-.038,art.mat("666a69",.42),true)
	_strip(deck_root,-.07,.07,-.017,stripe,true)
	var parts := []
	var rails := []
	for i in Site.STEPS:
		var t0 := float(i)/Site.STEPS
		var t1 := float(i+1)/Site.STEPS
		for offset in [0,-half,half]:
			var a := _at(t0,offset,Site.deck(layers,t0))
			var b := _at(t1,offset,Site.deck(layers,t1))
			var axis := (b-a).normalized()
			var z := axis.cross(Vector3.UP).normalized()
			var basis := Basis(axis,z.cross(axis),z)
			var center := (a+b)*.5
			if offset==0:
				parts.append({"center":center-Vector3.UP*.31,"size":Vector3(a.distance_to(b)+.24,.46,2*half),"basis":basis})
			else:
				rails.append({"center":center+Vector3.UP*.32,"size":Vector3(a.distance_to(b)+.05,.73,.16),"basis":basis})
	for pair in [[parts,concrete],[rails,steel]]:
		var mesh := MeshInstance3D.new()
		mesh.mesh = PCGMeshBuildUtil.boxes(pair[0])
		mesh.material_override = pair[1]
		deck_root.add_child(mesh)
	for t in [.2,.35,.5,.65,.8]:
		var h := Site.deck(layers,t)-.35
		for side in [-1,1]:
			art.piece(deck_root,_at(t,side*(half+.35),h*.5),Vector3(.64,h,.64),concrete,true)
		art.piece(deck_root,_at(t,0,h-.15),Vector3(.7,.48,2*half+1.4),concrete).rotation.y = -Site.axis(road,t).angle()

func _props():
	if layers.yard and road.kind=="line":
		art.yard(furniture,style,Site.extent(road))
	# Keep a clear approach to each entrance. Stations and planters occupy
	# separate curb intervals, outside the carriageway.
	for side in [-1,1]:
		for i in (8 if road.kind=="ring" else 5):
			var t := float(i)/8 if road.kind=="ring" else lerpf(.025,.975,i/4.0)
			var base := _at(t,side*(road.width*.5+.72),0)
			var safe := true
			for door in doors:
				var approach := Site.closest(road,door)
				if Geometry2D.get_closest_point_to_segment(Vector2(base.x,base.z),approach,door).distance_to(Vector2(base.x,base.z))<2.8:
					safe = false
					break
			if not safe:
				continue
			var node := Node3D.new()
			furniture.add_child(node)
			node.position = base
			node.rotation.y = -Site.axis(road,t).angle()+(PI if side<0 else 0.0)
			if layers.lights:
				art.piece(node,Vector3.UP*2.6,Vector3(.13,5.2,.13),steel,true)
				art.piece(node,Vector3(0,5.2,-.6),Vector3(.13,.13,1.3),steel)
				art.piece(node,Vector3(0,5.16,-1.3),Vector3(.4,.19,.74),steel)
				art.piece(node,Vector3(0,5.05,-1.3),Vector3(.34,.04,.65),stripe)
			if layers.bins:
				art.piece(node,Vector3(-.66,.51,0),Vector3(.55,1,.55),steel,true)
				art.piece(node,Vector3(-.66,.9,0),Vector3(.59,.1,.59),stripe,true)
				art.piece(node,Vector3(-.66,1.37,.32),Vector3(.08,2.74,.08),steel)
				art.piece(node,Vector3(-.66,2.6,.32),Vector3(1.21,.42,.1),art.mat("197370"))
			if layers.stops and i%2==1:
				for x in [.46,2.5]:
					art.piece(node,Vector3(x,1.35,.59),Vector3(.11,2.7,.11),steel)
				art.piece(node,Vector3(1.5,2.71,.12),Vector3(2.65,.15,1.41),stripe)
				art.piece(node,Vector3(1.5,1.57,.6),Vector3(2,.75,.13),concrete)
				art.piece(node,Vector3(1.5,.42,.21),Vector3(2,.84,.61),steel)
			elif layers.trees:
				art.piece(node,Vector3(1.1,.31,.21),Vector3(1.16,.62,1.15),concrete)
				art.piece(node,Vector3(1.1,1.48,.21),Vector3(.21,2.96,.21),steel,true)
				for j in 3:
					var leaf := SphereMesh.new()
					leaf.radial_segments = 9
					leaf.rings = 4
					var item: MeshInstance3D = art.piece(node,Vector3(.71+j*.36,3+(j%2)*.65,.21),Vector3(1.27,1,1.27),art.mat("778249" if j==1 else "576337",.7))
					item.mesh = leaf
