extends SubViewportContainer

signal picked(id: String)
const Art = preload("res://scripts/district/district_art.gd")
var art := Art.new()
var view := SubViewport.new()
var camera := Camera3D.new()
var ground := Node3D.new()
var buildings := Node3D.new()
var outline := Node3D.new()
var target := Vector3(0,3,0)
var yaw := .42
var pitch := .61
var span := 90.0
var bounds := {}
var infra := preload("res://scripts/district/infrastructure.gd").new(art)
var site_span := 90.0
var rotations := {}
var white := false
var cutaway := false
var flight_paint := StandardMaterial3D.new()
var debug_uv := false
var checker := ShaderMaterial.new()
var aimed := ""
var tag := Label.new()

func _ready():
	stretch = true
	flight_paint.albedo_color = Color("cc7335")
	checker.shader = preload("res://shaders/wall_uv_debug.gdshader")
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_2X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	view.add_child(camera)
	view.add_child(ground)
	view.add_child(buildings)
	view.add_child(outline)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.environment = Environment.new()
	var env := camera.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("242e38")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dce6f5")
	env.ambient_light_energy = .44
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffead0")
	sun.light_energy = .91
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 195
	sun.shadow_bias = .04
	sun.rotation_degrees = Vector3(-47,-32,0)
	view.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-39,146,0)
	fill.light_energy = .24
	fill.light_color = Color("c7dcfa")
	view.add_child(fill)
	var grid := ImmediateMesh.new()
	var grid_node := MeshInstance3D.new()
	grid_node.mesh = grid
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color("303b45")
	grid.surface_begin(Mesh.PRIMITIVE_LINES,ink)
	for i in range(-130,131,5):
		grid.surface_add_vertex(Vector3(i,-.8,-130))
		grid.surface_add_vertex(Vector3(i,-.8,130))
		grid.surface_add_vertex(Vector3(-130,-.8,i))
		grid.surface_add_vertex(Vector3(130,-.8,i))
	grid.surface_end()
	view.add_child(grid_node)
	add_child(tag)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("6ee5cc")
	bg.set_corner_radius_all(5)
	bg.content_margin_left = 9
	bg.content_margin_right = 9
	bg.content_margin_top = 3
	bg.content_margin_bottom = 3
	tag.add_theme_stylebox_override("normal",bg)
	tag.add_theme_color_override("font_color",Color("102629"))
	resized.connect(update_camera)
	update_camera()

func sync(design, build, selected: String):
	var changed: bool = infra.road!=design.state.road
	infra.styles = design.styles
	infra.refresh(ground,design.state,build.entries)
	var extent: Vector2 = design.Site.extent(design.state.road)
	site_span = maxf(90,extent.x*1.03+extent.y*.35)
	if changed:
		frame("all")
	bounds.clear()
	for id in design.LOTS:
		if design.state.road.kind=="plan" and design.LOTS.find(id)>=design.state.road.islands.size():
			continue
		var b: Dictionary = design.state.lots[id]
		var f: PCGBuildingFootprint = design.footprint(id,b)
		var mid := (f.polygon[0]+f.polygon[2])*.5
		var dim := Vector3(f.polygon[0].distance_to(f.polygon[1]),f.height() if b.active else .1,f.polygon[1].distance_to(f.polygon[2]))
		bounds[id] = AABB(Vector3(mid.x-dim.x*.5,0,mid.y-dim.z*.5),dim)
		rotations[id] = -(f.polygon[1]-f.polygon[0]).angle()
		if not b.active:
			continue
		var entry: Dictionary = build.entries[id]
		var key: String = b.style + str(white) + str(debug_uv)
		if entry.get("display","") != key:
			art.dress(entry,b,design.styles[b.style],white)
			if not entry.has("original_inner"):
				entry.original_inner = entry.root.get_node("InnerWalls").material_override
			if debug_uv:
				entry.root.get_node("OuterWalls").material_override = checker
				entry.root.get_node("InnerWalls").material_override = checker
			else:
				entry.root.get_node("InnerWalls").material_override = entry.original_inner
			entry.display = key
	for id in build.entries:
		var root: Node3D = build.entries[id].root
		var open: bool = cutaway and id==selected
		for node in root.get_children():
			if node.name=="DerivedSolid":
				continue
			if node.name=="InteriorStructure":
				for part in node.get_children():
					var kind := String(part.get_meta("structure_kind",""))
					var floor_index := int(part.get_meta("floor",0))
					var upper: int = mini(1,build.entries[id].footprint.floors-1)
					part.visible = not open or (kind in ["floor_slab","corridor","partition","door_leaf"] and floor_index==upper) or (kind=="stair_flight" and floor_index==0)
					if kind=="stair_flight":
						if not part.has_meta("paint"):
							part.set_meta("paint",part.material_override)
						part.material_override = flight_paint if open else part.get_meta("paint")
			else:
				node.visible = not open
	select_lot(selected)

func select_lot(id: String):
	aimed = id
	for item in outline.get_children():
		item.free()
	var box: AABB = bounds[id].grow(.19)
	if cutaway:
		box.size.y = .28
	var line := art.mat("61fadc") as StandardMaterial3D
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for x in [box.position.x,box.end.x]:
		for z in [box.position.z,box.end.z]:
			art.piece(outline,Vector3(x,box.get_center().y,z),Vector3(.074,box.size.y,.074),line)
	for y in [.05,box.end.y]:
		for x in [box.position.x,box.end.x]:
			art.piece(outline,Vector3(x,y,box.get_center().z),Vector3(.085,.085,box.size.z),line)
		for z in [box.position.z,box.end.z]:
			art.piece(outline,Vector3(box.get_center().x,y,z),Vector3(box.size.x,.085,.085),line)
	var pivot := box.get_center()
	for edge in outline.get_children():
		edge.position = pivot+(edge.position-pivot).rotated(Vector3.UP,rotations[id])
		edge.rotation.y = rotations[id]
	tag.text = id
	update_camera()

func frame(mode: String):
	match mode:
		"top":
			yaw = 0
			pitch = PI*.5-.001
			target = Vector3.ZERO
			span = maxf(77,site_span*.92)
			if not infra.road.is_empty():
				var extent := infra.Site.extent(infra.road)
				span = maxf(extent.x*1.1,extent.y*minf(size.x/size.y,1.5)*1.23)
		"focus":
			target = bounds[aimed].get_center()
			yaw = .35 if aimed.begins_with("A") else PI+.35
			pitch = .39
			span = 36
		"all":
			yaw = .42
			pitch = .61
			target = Vector3(0,3,0)
			span = site_span
	update_camera()

func update_camera():
	if not camera.is_inside_tree() or size.y<=1:
		return
	camera.size = span * maxf(1.0,size.x/size.y*.66)
	camera.position = target+Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*108
	camera.look_at(target)
	if bounds.has(aimed):
		var box: AABB = bounds[aimed]
		tag.position = camera.unproject_position(box.get_center()+Vector3.UP*(box.size.y*.5+.9))-Vector2(19,25)

func pick_at(point: Vector2) -> String:
	var origin := camera.project_ray_origin(point)
	var ray := camera.project_ray_normal(point)
	var best := INF
	var chosen := ""
	for id in bounds:
		var pivot: Vector3 = bounds[id].get_center()
		var local_origin := pivot+(origin-pivot).rotated(Vector3.UP,-rotations[id])
		var hit: Variant = bounds[id].intersects_ray(local_origin,ray.rotated(Vector3.UP,-rotations[id]))
		if hit!=null and local_origin.distance_to(hit)<best:
			chosen = id
			best = local_origin.distance_to(hit)
	return chosen

func _gui_input(event):
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				var id := pick_at(event.position)
				if id!="":
					picked.emit(id)
					if event.double_click:
						frame("focus")
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				span = clampf(span*(.9 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.11111),12,260)
				update_camera()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x*.007
			pitch = clampf(pitch+event.relative.y*.006,.13,PI*.5-.001)
			update_camera()
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			target += (-camera.basis.x*event.relative.x+camera.basis.y*event.relative.y)*camera.size/size.x
			update_camera()
