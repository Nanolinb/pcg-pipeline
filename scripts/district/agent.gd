extends SceneTree

# Stateless adapter. No agent-selected paths, scripts or resource loads.
const Design = preload("res://scripts/district/level_design.gd")
const Build = preload("res://scripts/district/district_build.gd")

func _initialize():
	call_deferred("_main")

func _main():
	var args := OS.get_cmdline_user_args()
	var design := Design.new()
	var holder := Node3D.new()
	var response := {"error":"invalid request"}
	if args.size()==1 and args[0].length()<32000:
		var input: Variant = JSON.parse_string(Marshalls.base64_to_utf8(args[0]))
		if input is Dictionary:
			response = _handle(input,design,holder)
	holder.free()
	design.history.dispose()
	print("DISTRICT_JSON "+JSON.stringify(response))
	quit()

func _handle(input: Dictionary, design, holder: Node3D) -> Dictionary:
	var exists := FileAccess.file_exists(Design.PATH)
	if exists:
		var err: String = design.reopen()
		if not err.is_empty():
			return {"error":err}
	var base: String = design.digest(design.state)
	var action: String = str(input.get("action"))
	var changes := []
	var draft := {}
	if action in ["preview","propose"]:
		draft = {"base":input.get("base"),"commands":input.get("commands")}
		var result: Dictionary = design.proposal(draft,true)
		if result.error!="":
			return result
		changes = result.changed
	elif action!="inspect":
		return {"error":"unknown action"}
	var build := Build.new()
	var err := build.sync(design,holder)
	if err!="":
		return {"error":err}
	if action=="propose":
		var saved := PCGAtomicStore.new().save(Design.OFFER,JSON.stringify(draft,"\t"))
		if not saved.ok:
			return {"error":saved.error}
	var forecast := []
	for row in build.batch.requirements:
		forecast.append({"key":row.key,"instances":row.slots.size(),"status":row.status})
	return {"error":"","base":base,"saved":exists,"changes":changes,"state":design.state,
		"styles":design.styles,"samples":design.samples,"network":build.batch.network,
		"forecast":forecast,"awaiting_human":action=="propose"}
