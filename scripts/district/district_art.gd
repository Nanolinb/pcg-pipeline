extends RefCounted

const Role = PCGBuildingComponentDefinition.Role
const WEATHER = preload("res://shaders/district.gdshader")
var cache := {}
var tex: ImageTexture
var cube := BoxMesh.new()
var tube := CylinderMesh.new()

func _init() -> void:
	var n := FastNoiseLite.new()
	n.frequency = 0.046
	n.fractal_octaves = 5
	var image := n.get_seamless_image(256,256)
	image.generate_mipmaps()
	tex = ImageTexture.create_from_image(image)
	tube.radial_segments = 16
	tube.height = 1
	tube.rings = 1

func mat(hex: String, wear := 0.0, facade := false) -> Material:
	var key := hex+str(wear)+str(facade)
	if not cache.has(key):
		if wear>0:
			var shader := ShaderMaterial.new()
			shader.shader = WEATHER
			shader.set_shader_parameter("paint", Color(hex))
			shader.set_shader_parameter("wear",wear)
			shader.set_shader_parameter("facade",facade)
			shader.set_shader_parameter("noise_map",tex)
			cache[key] = shader
		else:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(hex)
			m.roughness = 0.78
			cache[key] = m
	return cache[key]

func piece(parent: Node3D, at: Vector3, size: Vector3, material: Material, round_shape := false) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = tube if round_shape else cube
	item.material_override = material
	item.position = at
	item.scale = size
	parent.add_child(item)
	return item

func yard(parent: Node3D,style: Dictionary,extent: Vector2):
	var concrete := mat(style.paving,.6)
	var metal := mat(style.steel)
	var paint := mat(style.stripe,.8)
	# The back service strip is outside all legal building footprints.
	for side in [-1,1]:
		for x in [-26,-7,10,26]:
			var pos := Vector3(x,0,side*(extent.y*.5-2.1))
			var skin := mat(style.accent,.85) if x%2==0 else metal
			piece(parent,pos+Vector3.UP*1.03,Vector3(5.4,2.06,2.15),skin)
			for j in 13:
				piece(parent,pos+Vector3(j*.419-2.51,1.1,0),Vector3(.09,2.04,2.24),skin)
			for h in [.07,2.07]:
				piece(parent,pos+Vector3.UP*h,Vector3(5.5,.13,2.28),metal)
			for j in 3:
				var barrel := pos+Vector3(3.3+j*.73,.48,0)
				piece(parent,barrel,Vector3(.65,.96,.65),paint if j==0 else metal,true)
				for h in [-.27,.27]:
					piece(parent,barrel+Vector3.UP*h,Vector3(.69,.07,.69),metal,true)
		for x in [-17,17]:
			var base := Vector3(x,0,side*(extent.y*.5-3.7))
			piece(parent,base+Vector3.UP*4,Vector3(.18,8,.18),metal,true)
			piece(parent,base+Vector3.UP*7.8,Vector3(.17,.15,2.9),metal)
		for z in [-1,1]:
			var previous := Vector3(-17,7.8,side*(extent.y*.5-3.7)+z)
			for step in range(1,17):
				var t := float(step)/16
				var end := Vector3(-17+34*t,7.8-6*t*(1-t),side*(extent.y*.5-3.7)+z)
				var delta := end-previous
				piece(parent,(previous+end)*.5,Vector3(delta.length(),.046,.046),metal).rotation.z = atan2(delta.y,delta.x)
				previous = end
	var rng := PCGDeterministicRng.create_stream("grit",{"purpose":"detail"})
	for j in 165:
		var s := rng.randf_range(.03,.26)
		var at := Vector3(rng.randf_range(-35,35),0,(-1 if j%2 else 1)*rng.randf_range(extent.y*.5-4,extent.y*.5-.3))
		piece(parent,at,Vector3(s,s*.5,s*.84),metal if j%4==0 else concrete).rotation.y = j

func dress(entry: Dictionary, b: Dictionary, style: Dictionary, white: bool) -> void:
	var root: Node3D = entry.root
	var f: PCGBuildingFootprint = entry.footprint
	var kit := Node3D.new()
	kit.name = "StyleKit"
	if root.has_node("StyleKit"):
		root.get_node("StyleKit").free()
	root.add_child(kit)
	var brass: bool = style.kit == "brass"
	var wall: String = style.walls[(b.seed+String(f.id).unicode_at(1))%style.walls.size()]
	var steel := mat(style.steel)
	var accent := mat(style.accent)
	var glass := mat(style.glass)
	var trim := mat(style.stripe)
	var canopy := mat(style.canopy)
	var chalk := mat("deddd6")
	root.get_node("OuterWalls").material_override = chalk if white else mat(wall,style.wear,true)
	root.get_node("BuildingCaps").material_override = mat("c9ccc9") if white else mat(style.roof,style.wear)
	root.get_node("WallRevealsAndCaps").material_override = chalk if white else mat(wall)
	var rng := PCGDeterministicRng.create_stream(str(b.seed),{"building":f.id,"purpose":"appearance"})
	for part in root.get_node("StandardComponents").get_children():
		var role: int = part.get_meta("component_role")
		var base := steel
		var second := glass
		match role:
			Role.DOOR, Role.DOUBLE_DOOR: second = accent
			Role.AWNING,Role.WINDOW_DRYING_ROD: base = canopy
			Role.PARAPET: base = trim if brass else mat(style.roof)
			Role.CORNER_POST: base = accent if brass else mat(style.roof)
			Role.ROOF_HATCH: base = accent
		for i in part.mesh.get_surface_count():
			part.set_surface_override_material(i,(mat("66737a") if i==1 else mat("aeb9bd")) if white else (base if i==0 else second))
		if not white and role in [Role.DOOR,Role.DOUBLE_DOOR]:
			var t: Transform3D = part.transform
			var wide := role==Role.DOUBLE_DOOR
			for j in 5:
				var bar := piece(kit,t*Vector3(0,.15+j*.1,.12),Vector3.ONE,steel)
				bar.basis = t.basis.scaled_local(Vector3(1.48 if wide else .72,.055,.06))
			var rail := piece(kit,t*Vector3(0,-.25,.13),Vector3.ONE,steel)
			rail.basis = t.basis.scaled_local(Vector3(.067,1.74,.06))
		if white or role!=Role.WINDOW or part.has_meta("window_open"):
			continue
		var t: Transform3D = part.transform
		if brass:
			piece(kit,t*Vector3(0,.66,.06),Vector3(1.21,.12,.26),trim).basis = t.basis.scaled_local(Vector3(1.21,.12,.26))
			if part.position.y>3.3 and rng.randf()<.46:
				for j in 5:
					var drape := piece(kit,t*Vector3((j-2)*.23,.51,.32),Vector3.ONE,canopy if j%2==0 else trim)
					drape.basis = t.basis.rotated(t.basis.x,.36).scaled_local(Vector3(.23,.06,.65))
		elif rng.randf()<.18:
			for j in 2:
				var board := piece(kit,t*Vector3(0,.19-j*.4,.12),Vector3.ONE,mat("775138") if j==0 else mat("936440"))
				board.basis = t.basis.rotated(t.basis.z,rng.randf_range(-.24,.24)).scaled_local(Vector3(1.22,.18,.06))
	if white:
		return
	var center := (f.polygon[0]+f.polygon[2])*.5
	var y := f.height()
	var side := 1
	var aligned := Node3D.new()
	kit.add_child(aligned)
	aligned.position = Vector3(center.x,0,center.y)
	aligned.rotation.y = -(f.polygon[1]-f.polygon[0]).angle()
	kit = aligned
	center = Vector2.ZERO
	var hub := Vector3(center.x+2.3,y,center.y+side*1.9)
	var size := Vector2(f.polygon[0].distance_to(f.polygon[1]),f.polygon[1].distance_to(f.polygon[2]))
	if size.x<8 or size.y<6:
		return
	var duct := Vector3(center.x-size.x*.5-.19,0,center.y+side*(size.y*.5-.4))
	for k in 2:
		var anchor := duct+Vector3(0,0,-side*k*.22)
		piece(kit,anchor+Vector3.UP*(y+.52)*.5,Vector3(.15,y+.52,.15),accent,true)
		for n in f.floors:
			piece(kit,anchor+Vector3.UP*(.35+3.2*n),Vector3(.23,.13,.23),steel,true)
		piece(kit,anchor+Vector3(1.18,y+.46,0),Vector3(2.5,.16,.16),accent)
	if b.sample=="depot":
		# Factory ventilators replace the apartment tank.
		for k in 2:
			var vent := hub+Vector3(0,.55,-side*k*3.5)
			piece(kit,vent,Vector3(2.4,1.1,2.1),steel)
			piece(kit,vent+Vector3.UP*.57,Vector3(1.75,.13,1.75),accent,true)
			for j in 6:
				piece(kit,vent+Vector3.UP*.66,Vector3(1.6,.08,.1),steel).rotation.y = j*.52
	elif b.sample=="block" or brass:
		_cistern(kit,hub,brass,accent,steel,side)
	else:
		for j in 3:
			piece(kit,hub+Vector3(0,.38,-side*j*1.31),Vector3(2.5,.12,1.2),glass).rotation.x = -.34
			piece(kit,hub+Vector3(0,.22,-side*j*1.31),Vector3(1.5,.44,.16),steel)
	for floor_no in range(1,f.floors):
		piece(kit,Vector3(center.x,floor_no*3.2,center.y),Vector3(size.x+.18,.14,size.y+.18),trim if brass else mat(style.roof))
	_sign(kit,f,center,y,side,steel if brass else accent,brass)

func _cistern(kit: Node3D, hub: Vector3, brass: bool, accent: Material, steel: Material, side: int):
	var tank := accent if brass else mat("756755",.95)
	# Rooftop cistern, retaining hoops and exhaust stacks.
	piece(kit,hub+Vector3.UP*.96,Vector3(1.68,1.92,1.68),tank,true)
	for h in [.12,.92,1.85]:
		piece(kit,hub+Vector3.UP*h,Vector3(1.76,.09,1.76),steel,true)
	piece(kit,hub+Vector3.UP*1.98,Vector3(.61,.12,.61),steel,true)
	for j in (3 if brass else 1):
		var pipe := hub+Vector3(1.31,0,-side*j*.6)
		var height := 2.7-j*.53
		piece(kit,pipe+Vector3.UP*height*.5,Vector3(.33,height,.33),accent if brass else steel,true)
		piece(kit,pipe+Vector3.UP*height,Vector3(.46,.23,.46),steel,true)

func _sign(kit, f, center: Vector2, y: float, side: int, material: Material, brass: bool):
	var front := Vector3(center.x,y-.38,-f.polygon[1].distance_to(f.polygon[2])*.5-.09)
	piece(kit,front,Vector3(2.8,.55,.12),material)
	var label := Label3D.new()
	label.text = ("ATELIER  " if brass else "SECTOR  ") + String(f.id)
	label.pixel_size = .009
	label.font_size = 39
	label.outline_size = 0
	label.position = front+Vector3(0,0,-side*.07)
	label.rotation.y = PI if side>0 else 0.0
	kit.add_child(label)
