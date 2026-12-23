extends SceneTree

const Source = preload("res://scripts/map_import/map_source.gd")

func _initialize():
	call_deferred("run")

func run():
	var ui = load("res://scenes/district_workbench.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	var count := OS.get_environment("PCG_BENCH_N").to_int()
	if count not in [10,100,500]:
		count = 10
	var source := Source.new()
	var data := {"type":"FeatureCollection","pcg_units":"m","features":[]}
	for i in count:
		var x := (i%25)*18
		var y := floori(float(i)/25)*16
		data.features.append({"type":"Feature","id":str(i),"properties":{"building":"warehouse","num_floors":1,"roof:shape":"round"},
			"geometry":{"type":"Polygon","coordinates":[[[x,y],[x+12,y],[x+12,y+10],[x,y+10],[x,y]]]}})
	var t := Time.get_ticks_usec()
	var error := source.parse(data)
	var parsed := Time.get_ticks_usec()
	var next := source.prepare(ui.plan,false,3)
	var prepared := Time.get_ticks_usec()
	if error!="" or next.added!=count or not ui._replace_plan(next.plan,"stress"):
		printerr("BENCH_FAIL ",error,ui.status_label.text)
		quit(1)
		return
	var committed := Time.get_ticks_usec()
	var unchanged = ui.building_nodes[ui.plan.footprints[-1].id]
	data.features[0].properties.num_floors = 2
	source.parse(data)
	var changed := source.prepare(ui.plan,true,3,true)
	var updated := Time.get_ticks_usec()
	if changed.updated!=1 or not ui._replace_plan(changed.plan,"one") or unchanged!=ui.building_nodes[ui.plan.footprints[-1].id]:
		printerr("BENCH_FAIL incremental ",changed.issues)
		quit(1)
		return
	var done := Time.get_ticks_usec()
	print("BENCH_MS N=",count," parse=", (parsed-t)*.001," draft=",(prepared-parsed)*.001," commit=",(committed-prepared)*.001," diff=",(updated-committed)*.001," update=",(done-updated)*.001," peak_static_mb=",OS.get_static_memory_peak_usage()/1048576.)
	if DisplayServer.get_name()!="headless":
		var samples := []
		for i in 26:
			ui.camera_yaw += .01
			ui._update_camera()
			await process_frame
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			if i>5: samples.append((now-done)*.001)
			done = now
		samples.sort()
		print("FRAME_MS N=",count," median=",samples[10]," p95=",samples[18]," size=",root.size)
	ui.queue_free()
	await process_frame
	quit()
