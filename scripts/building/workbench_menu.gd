extends GridContainer

## Stable keys keep tool selection independent of translated labels and canvas modes.
signal requested(key: String)
const TITLES := {
	"building":"建筑", "interior":"室内", "facade":"立面", "roof":"屋顶",
	"road":"道路", "bridge":"廊桥", "map":"地图", "land":"用地",
}
var current := ""
var buttons := {}
var pages := {}
var sections := {}
var tools: ScrollContainer
var inspector: ScrollContainer

func setup(left: ScrollContainer, right: ScrollContainer) -> void:
	columns = 4
	add_theme_constant_override("h_separation",5)
	add_theme_constant_override("v_separation",5)
	tools = left
	inspector = right
	var group := ButtonGroup.new()
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(stack)
	for key in TITLES:
		var button := Button.new()
		button.text = TITLES[key]
		button.name = key
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(requested.emit.bind(key))
		for state in ["normal","hover","pressed","hover_pressed"]:
			var style := StyleBoxFlat.new()
			style.set_corner_radius_all(5)
			style.content_margin_top = 6
			style.content_margin_bottom = 6
			if state.contains("pressed"):
				style.bg_color = Color("24665f")
				style.border_color = Color("82e4cb")
				style.border_width_bottom = 2
			else:
				style.bg_color = Color("364c54" if state=="hover" else "24353d")
			button.add_theme_stylebox_override(state,style)
		add_child(button)
		buttons[key] = button
		var page := VBoxContainer.new()
		page.name = key
		page.add_theme_constant_override("separation",6)
		stack.add_child(page)
		pages[key] = page

func section(parent: VBoxContainer, keys: Array) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",9)
	parent.add_child(box)
	sections[box] = keys
	return box

func select(key: String) -> void:
	for id in buttons:
		buttons[id].set_pressed_no_signal(id == key)
	if key == current:
		return
	current = key
	for id in pages:
		pages[id].visible = id == key
	for box in sections:
		box.visible = key in sections[box]
	tools.scroll_vertical = 0
	inspector.scroll_vertical = 0
