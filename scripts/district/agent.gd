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
	if input.get("action") in ["building_inspect","building_preview","building_propose"]:
		return _building(input)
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

const Layout = preload("res://scripts/building/sample_layout.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Assets = preload("res://scripts/building/plan_assets.gd")

func _building(input: Dictionary) -> Dictionary:
	var catalog := PCGBuildingComponentCatalog.new()
	catalog.load_from("res://assets/building_components")
	var saved := Doc.read(catalog)
	if saved.error!="":
		return {"error":saved.error}
	var plan: PCGBuildingPlan = saved.plan
	var base := Doc.revision(plan)
	var offer: Variant = input.get("offer")
	var submit: bool = input.action=="building_propose"
	if input.action!="building_inspect":
		var issue := Layout.validate_offer(plan,offer)
		if issue!="":
			return {"error":issue}
		plan = Layout.from_offer(plan,offer)
		if plan.footprints.is_empty():
			return {"error":"没有能容纳样本的位置"}
	var built := PCGBuildingGenerator.new().build_plan(plan,catalog)
	if not built.errors.is_empty():
		return {"error":" / ".join(built.errors)}
	var roots := {}
	for node in built.buildings:
		roots[node.get_meta("footprint_id")] = node
	var assets := Assets.new()
	assets.scan()
	var batch := assets.forecast(plan,roots,catalog)
	built.root.free()
	if batch.error!="":
		return {"error":batch.error}
	var rows := []
	for r in batch.requirements:
		rows.append({"family":r.family,"brief":r.brief,"instances":r.slots.size(),"mm":r.mm,
			"task":r.task,"options":r.options,"pinned":r.pinned})
	if submit:
		var write := PCGAtomicStore.new().save(Layout.OFFER,JSON.stringify(offer,"\t"))
		if not write.ok:
			return {"error":write.error}
	return {"error":"","base":base,"layout_limits":Layout.LIMITS,"plan":plan.semantic_data(),
		"site":plan.site,"forecast":rows,"awaiting_human":submit}
