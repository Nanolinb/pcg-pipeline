extends SceneTree
const Design = preload("res://scripts/district/level_design.gd")
const Build = preload("res://scripts/district/district_build.gd")
var d := Design.new()
var build := Build.new()
var holder := Node3D.new()
var checks := 0
var failures := 0
var tmp := "user://district_test_%d" % OS.get_process_id()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1

func _initialize():
	call_deferred("_run")

func _run():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp))
	var start := Time.get_ticks_msec()
	var err := build.sync(d,holder)
	check(err=="","initial "+err)
	if err=="":
		_demand()
		_commands()
		_stress()
		_sites()
		_channels()
		_interiors()
	print("DISTRICT_MS: ",Time.get_ticks_msec()-start)
	for file in DirAccess.get_files_at(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp.path_join(file)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	holder.free()
	d.history.dispose()
	print("DISTRICT_CHECKS: ",checks," failed: ",failures)
	if failures == 0:
		print("DISTRICT_RESULT: PASS")
	quit(1 if failures else 0)

func _demand():
	var batch := build.batch
	print("DEMO: ",batch.instances," instances, ",batch.requirements.size()," groups")
	check(batch.instances==965 and batch.requirements.size()==24,"demo golden")
	check(batch.errors.is_empty(),"L0 valid")
	var ids := {}
	for group in batch.requirements:
		for key in group.slots:
			check(not ids.has(key),"unique "+key)
			ids[key] = true
	check(ids.size()==batch.instances,"traceability")
	check(Build.Demand.export_batch(batch,tmp+"/batch.json")=="","export batch")
	var store := PCGAssetTaskStore.new()
	var clean := Build.Demand.new()
	var preview := clean.forecast(build.entries,d)
	var created := clean.handoff(preview,tmp)
	check(created.error=="" and created.count==24,"write real L0 files "+created.error)
	clean.tasks = store.list_tasks(tmp)
	check(store.last_report.is_empty() and clean.tasks.size()==24,"reload L0")
	check(clean.forecast(build.entries,d).drafts.is_empty(),"reuse")
	check(clean.handoff(preview,tmp).error!="" and store.list_tasks(tmp).size()==24,"prevent duplicate")
	if not clean.tasks.is_empty():
		clean.tasks[0].status = &"rejected"
		check(clean.forecast(build.entries,d).drafts.size()==1,"rejected is missing")
		clean.tasks[0].status = &"assigned"
		clean.tasks[0].target_size *= 2
		check(clean.forecast(build.entries,d).drafts.size()==1,"mismatched size")
	var first := d.digest(d.state)
	var stable: Node3D = build.entries.A1.root
	check(d.execute([{"op":"style","style":"boho"}])=="" and build.sync(d,holder)=="","swap")
	check(build.rebuilt.is_empty() and stable==build.entries.A1.root,"reuse geometry")
	check(clean.forecast(build.entries,d).drafts.size()==24,"style not reused")
	check(build.batch.network==batch.network,"routes unchanged")
	var other := {}
	for group in build.batch.requirements:
		for key in group.slots:
			other[key] = true
	check(other==ids,"slot set unchanged")
	d.history.undo()
	check(d.digest(d.state)==first and build.sync(d,holder)=="","undo style")
	check(d.execute([{"op":"edit","id":"A2","field":"floors","value":5}])=="","height")
	check(build.sync(d,holder)=="" and build.rebuilt==["A2"] and build.entries.A1.root==stable,"local rebuild")
	var keep: Node3D = build.entries.A2.root
	build.catalog.errors.append("injected")
	check(build.sync(d,holder)!="" and keep==build.entries.A2.root,"bad catalog retains preview")
	build.catalog.errors.clear()
	d.history.undo()
	check(build.sync(d,holder)=="" and build.batch==batch,"round trip")
	d.history.clear_history()

func _commands():
	var initial := d.state.duplicate(true)
	var seed_cmd := {"op":"grow","seed":789}
	var proposal := {"base":d.digest(initial),"commands":[seed_cmd,{"op":"style","style":"boho"}]}
	var p := d.proposal(proposal)
	check(p.error=="" and d.state==initial and not d.history.undo_redo.has_undo(),"preview pure")
	check(d.proposal(proposal,true).error=="" and d.state==p.next,"proposal commit")
	check(d.proposal(proposal,true).error!="","reject stale")
	d.history.undo()
	check(d.state==initial,"single undo")
	d.history.redo()
	check(d.state==p.next,"redo")
	d.history.undo()
	var lock := {"op":"lock","id":"A2","locked":true}
	check(d.execute([lock])=="","lock")
	var locked: Dictionary = d.state.lots.A2.duplicate(true)
	check(d.execute([seed_cmd,{"op":"style","style":"boho"}],true)=="" and d.state.lots.A2==locked,"lock protects style and grow")
	var old := d.state.duplicate(true)
	var total := d.history.committed_count()
	var range_command := {"op":"range","sample":"block","field":"floors","low":2,"high":3}
	check(d.execute([range_command])!="" and d.state==old,"locked range conflict")
	for bad in [null,[],{},{"op":"save","path":"unsafe"},lock,range_command,
			{"op":"reroll","id":"A2"},{"op":"grow","seed":123.45},{"op":"style","style":"unknown"},
			{"op":"reroll","id":"X"},{"op":"sample","id":"A1","sample":{}},
			{"op":"edit","id":"B2","field":"locked","value":false},{"op":"grow","seed":2,"extra":"x"}]:
		check(d.execute([{"op":"grow","seed":888},bad],true)!="" and d.state==old,"invalid transaction")
	for val in [null,{},true,"3",0,-1,6,3.5,INF,NAN]:
		check(d.execute([{"op":"edit","id":"B2","field":"floors","value":val}],true)!="","bounds")
	check(total==d.history.committed_count(),"no phantom history")
	var path := tmp+"/project.json"
	check(d.save(path)=="","save")
	check(not PCGAtomicStore.new().save(path,"bad","before_commit").ok,"fault")
	var fresh := Design.new()
	check(fresh.reopen(path)=="" and fresh.state==old and d.digest(old)==d.digest(fresh.state),"reopen")
	for doc in [null,[],{},{"schema":2},true,"invalid"]:
		PCGAtomicStore.new().save(path,JSON.stringify(doc))
		check(fresh.reopen(path)!="" and fresh.state==old,"malformed save")
	var broken := old.duplicate(true)
	broken.lots.B3.bays = 1000
	PCGAtomicStore.new().save(path,JSON.stringify(broken))
	check(fresh.reopen(path)!="" and fresh.state==old,"tamper rejection")
	fresh.history.dispose()
	lock.locked = false
	check(d.execute([lock,range_command])=="" and d.state.lots.A2.floors==3,"constrain unlocked")
	check(d.execute([{"op":"edit","id":"A2","field":"floors","value":4}],true)!="","agent bound")
	var vacant := []
	for id in Design.LOTS:
		vacant.append({"op":"edit","id":id,"field":"active","value":false})
	check(d.execute(vacant)!="","no empty scene")
	check(d.execute([vacant[0]])=="" and build.sync(d,holder)=="" and not build.entries.has("A1"),"vacate")
	d.history.undo()
	check(build.sync(d,holder)=="" and build.entries.has("A1"),"restore")

func _stress():
	var reference := Design.new()
	reference.state = d.state.duplicate(true)
	for seed_value in 128:
		var op := [{"op":"grow","seed":seed_value}]
		check(d.execute(op)=="" and reference.execute(op)=="" and d.state==reference.state,"determinism")
		var plan := d.plan()
		check(plan.validation_errors().is_empty(),"valid plan")
		var occupied: Array[Rect2] = []
		for f in plan.footprints:
			var rect := Rect2(f.polygon[0],f.polygon[2]-f.polygon[0]).abs()
			check(rect.end.y<=-6 or rect.position.y>=6,"main road clearance")
			for other in occupied:
				check(not rect.grow(1.3).intersects(other.grow(1.3)),"separation")
			occupied.append(rect)
		if seed_value%8==0:
			var err := build.sync(d,holder)
			check(err=="" and build.batch.network.paths.size()==9,"actual geometry "+err)
			for entry in build.entries.values():
				check(absf(entry.door.z)>5.5 and absf(entry.door.z)<9.1,"street access")
			check(build.batch.errors.is_empty(),"task budgets")
	reference.history.dispose()

func _sites():
	var before := d.state.duplicate(true)
	for kind in ["ring","arc","line"]:
		var c := {"op":"road","kind":kind,"length":124 if kind=="ring" else 92,"width":10,"bend":40}
		var err := d.execute([c])
		check(err=="","road "+kind+err)
		if err!="":
			continue
		err = build.sync(d,holder)
		check(err=="","build "+kind+err)
		if err!="":
			continue
		var first: Dictionary = build.batch.network.paths[0]
		check(first.center.size()==97 and first.width==10,"curve samples")
		if kind=="ring":
			check(Vector2(first.center[0][0],first.center[0][1]).distance_to(Vector2(first.center[-1][0],first.center[-1][1]))<.001,"ring closed")
		for item in build.entries.values():
			var poly: PackedVector2Array = item.footprint.polygon
			for pt in poly:
				check(pt.distance_to(Design.Site.closest(d.state.road,pt))>=6,"curb")
		check(d.execute([{"op":"layer","field":"bridge","value":true}])=="" and build.sync(d,holder)=="" and build.rebuilt.is_empty(),"bridge isolated")
		var deck: Array = build.batch.network.paths[1].center_xyz
		check(deck[0][1]==0 and deck[-1][1]==0 and deck[48][1]==5,"grade")
		check(d.execute([{"op":"layer","field":"bridge","value":false}])=="","remove bridge")
		check(d.execute([{"op":"lock","id":"A2","locked":true}])=="","lock")
		c.width = 8
		check(d.execute([c])!="" and d.state.road.width==10,"locked road conflict")
		d.history.undo()
	var plan := {"op":"trace","islands":[[-20000,-10000,10000,8000],[0,1000,6800,14000]]}
	check(d.execute([plan],true)!="","manual trace only")
	check(d.execute([plan])=="" and build.sync(d,holder)=="" and build.entries.size()==2,"two islands")
	check(build.batch.network.paths.is_empty(),"no implicit roads")
	check(d.polygon(d.state,"A2")[1].is_equal_approx(Vector2(6.8,15)),"calibration")
	var history_count := d.history.committed_count()
	for shapes in [[],[null],[[0,0,2,3]],[[0,0,9000,9000],[1000,0,9000,9000]]]:
		check(d.execute([{"op":"trace","islands":shapes}])!="","bad islands")
	check(history_count==d.history.committed_count(),"bad import atomic")
	check(d.save(tmp+"/paper.json")=="" and d.reopen(tmp+"/paper.json")=="","paper round trip")
	before.erase("road")
	before.erase("layers")
	before.schema = 1
	check(d.validate(before)=="" and before.schema==3 and before.road==Design.Site.INITIAL,"schema migration")

func _channels():
	var contour := PackedVector2Array([Vector2.ZERO,Vector2(6,0),Vector2(6,5),Vector2(0,5)])
	var opening := {"edge_index":0,"s0":1.0,"s1":2.0,"y0":1.0,"y1":2.0,"depth":.18}
	var shell := PCGBuildingMeshFactory.thick_shell(contour,6.4,.18,[opening])
	check(shell.errors.is_empty(),"wall with cut")
	for part in ["outer","inner","details","combined"]:
		var a: Array = shell[part].surface_get_arrays(0)
		var count: int = a[Mesh.ARRAY_VERTEX].size()
		check(a[Mesh.ARRAY_TEX_UV2].size()==count and a[Mesh.ARRAY_TANGENT].size()==count*4 and a[Mesh.ARRAY_COLOR].size()==count,"wall streams "+part)
		for i in count:
			var uv: Vector2 = a[Mesh.ARRAY_TEX_UV][i]
			var uv2: Vector2 = a[Mesh.ARRAY_TEX_UV2][i]
			var tangents: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
			var tangent := Vector3(tangents[4*i],tangents[4*i+1],tangents[4*i+2])
			var n: Vector3 = a[Mesh.ARRAY_NORMAL][i]
			check(absf(n.dot(tangent))<.002 and absf(tangent.length()-1)<.002,"TBN "+part)
			check(uv2.x>=0 and uv2.y>=0 and uv2.x<=1 and uv2.y<=1,"normalized")
			if part=="outer" and n.z<-.99:
				var v: Vector3 = a[Mesh.ARRAY_VERTEX][i]
				check(uv.is_equal_approx(Vector2(v.x,v.y)) and uv2.is_equal_approx(uv/Vector2(6,6.4)),"meter mapping around hole")
	var panel := PCGBuildingMeshFactory.wall_panel(1.73,3.18,[],Vector2(1.76,3.21),Vector2(7,6.4))
	var a := panel.surface_get_arrays(0)
	for i in a[Mesh.ARRAY_VERTEX].size():
		var v: Vector3 = a[Mesh.ARRAY_VERTEX][i]
		var expected := Vector2(1.76-v.x,3.21+v.y)
		check(a[Mesh.ARRAY_TEX_UV][i].is_equal_approx(expected) and a[Mesh.ARRAY_TEX_UV2][i].is_equal_approx(expected/Vector2(7,6.4)),"panel joins facade")

func _interiors():
	const Routes = preload("res://scripts/building/interior_routes.gd")
	var fresh := Design.new()
	var local := Build.new()
	var model := Node3D.new()
	check(local.sync(fresh,model)=="","interior demo")
	var count := 0
	for row in local.batch.requirements:
		if row.category=="stairs":
			count += row.slots.size()
	check(count==8,"default stair inventory")
	var before := fresh.state.duplicate(true)
	var spec := {"use":"office","stairs":[2000,2000,7200,2000],"halls":[[1500,4600,9000,4600],[9000,4600,9000,7400]]}
	var edit := {"op":"interior","id":"A2","spec":spec}
	check(fresh.execute([edit])=="" and local.sync(fresh,model)=="" and local.rebuilt==["A2"],"office local")
	var interior: Node3D = local.entries.A2.root.get_node("InteriorStructure")
	check(interior.get_meta("stair_flights")==3 and interior.get_meta("slab_count")==3,"one per floor interval")
	var f: PCGBuildingFootprint = local.entries.A2.footprint
	var solved := Routes.solve(f)
	var mid: Vector2 = (solved.stair.a+solved.stair.b)*.5
	var halls := 0
	for part in interior.get_children():
		if part.get_meta("structure_kind")==&"floor_slab":
			check(part.get_meta("openings").size()==1,"stairwell")
			var faces: PackedVector3Array = part.mesh.get_faces()
			var hits := 0
			for j in range(0,faces.size(),3):
				if Geometry3D.ray_intersects_triangle(Vector3(mid.x,5,mid.y),Vector3.DOWN,faces[j],faces[j+1],faces[j+2])!=null:
					hits += 1
			check(hits==0,"no slab covering the stair")
		if part.get_meta("structure_kind")==&"corridor":
			halls += 1
	check(halls==4,"all storeys")
	for col in PCGBuildingInteriorGenerator.new()._column_parts(f,solved.zones):
		for zone in solved.zones:
			check(not Geometry2D.is_point_in_polygon(Vector2(col.center.x,col.center.z),zone),"clear circulation")
	var good := fresh.state.duplicate(true)
	for invalid in [{"use":"other","stairs":[],"halls":[]},{"use":"office","stairs":[0,0,1,1],"halls":[]},
			{"use":"office","stairs":[],"halls":[[100,100,3000,3000]]},{"use":"office","stairs":spec.stairs,"halls":[spec.stairs]},
			{"use":"office","stairs":[1,2,null,0],"halls":[]},{}]:
		check(fresh.execute([{"op":"interior","id":"A2","spec":invalid}],true)!="" and fresh.state==good,"invalid path")
	fresh.history.undo()
	check(fresh.state==before,"route undo")
	fresh.history.redo()
	check(fresh.save(tmp+"/office.json")=="","route save")
	fresh.history.undo()
	check(fresh.reopen(tmp+"/office.json")=="" and fresh.state==good,"route reopen")
	var a := PCGBuildingFootprint.new()
	a.id = "east"
	a.polygon = PackedVector2Array([Vector2(0,0),Vector2(10,0),Vector2(10,8),Vector2(0,8)])
	a.floor_height = 3.1
	var b: PCGBuildingFootprint = a.duplicate(true)
	b.id = "west"
	b.polygon = Transform2D(0,Vector2(10,0))*a.polygon
	b.floor_height = 2.6
	var gen := PCGBuildingInteriorGenerator.new()
	for sections in [[a,b],[b,a]]:
		var result := gen.build(sections)
		check(result.connections==2,"touching split levels")
		check(gen.shared_passages(a,sections).size()==1 and gen.shared_passages(b,sections).size()==1,"both walls open")
		for part in result.root.get_children():
			if part.get_meta("structure_kind")==&"floor_steps":
				var zone: PackedVector2Array = part.get_meta("zone")
				check(zone[0].x>zone[1].x,"ascending west to east")
		result.root.free()
	var combined := PCGBuildingFootprint.new()
	combined.id = "compound"
	combined.polygon = FootprintGeometryOps.fuse(a.polygon,[b.polygon])
	combined.fused_sections = [a,b]
	combined.fused_floor_offsets = PackedInt32Array([0,0])
	var built := local.generator.build_building(combined,"district",local.catalog)
	check(built.errors.is_empty(),"real edge fusion")
	if built.root:
		check(built.root.get_meta("floor_connection_count")==2,"actual fused stairs")
		built.root.free()
	model.free()
	fresh.history.dispose()
