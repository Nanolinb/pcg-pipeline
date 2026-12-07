extends Window

signal edit_shortcut(event: InputEvent)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_Z and (event.ctrl_pressed or event.meta_pressed):
		edit_shortcut.emit(event)
		get_viewport().set_input_as_handled()
