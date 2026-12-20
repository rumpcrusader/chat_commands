extends Node
## Chat Commands: slash /commands in the desktop chat box (world/ui/chat_box.gd).
## Suggestions come from the debug console's help output (including mod commands) and from
## commands registered through api.gd. Registered commands run their callables; other commands
## delegate to Settings.debug_console so behaviour matches the console and its mod wrappers.
## Non-command messages keep the chat box's own submit path. Only while developer tools are on.

const COMMANDS := preload("res://mods/chat_commands/commands.gd")
const OVERLAY := preload("res://mods/chat_commands/overlay.gd")
const DEV := preload("res://world/dev_tools.gd")
const CHAT_BOX := "res://world/ui/chat_box.gd"
const ATTACH_FRAMES := 120

var _attachments: Dictionary = {}   # chat box -> ChatAttachment
var _attaching: Dictionary = {}     # chat boxes currently waiting for their field
var _help_console_id: int = 0
var _help_entries: Array = []
var _help_loaded: bool = false
var _help_loading_id: int = 0


func _ready() -> void:
	set_process(false)
	Mods.on_node(CHAT_BOX, _attach_chat)


func _exit_tree() -> void:
	_attaching.clear()
	for chat: Variant in _attachments.keys():
		_detach_chat(chat, true)


func _attach_chat(chat: Node) -> void:
	var chat_id: int = chat.get_instance_id()
	if _attachments.has(chat) or _attaching.has(chat_id):
		return
	_attaching[chat_id] = true
	for i in ATTACH_FRAMES:
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if not is_instance_valid(chat) or not chat.is_inside_tree():
			_attaching.erase(chat_id)
			return
		if chat.get("field") is LineEdit:
			break
		await get_tree().process_frame
	if not is_instance_valid(self) or not is_inside_tree():
		_attaching.erase(chat_id)
		return
	_attaching.erase(chat_id)
	if not is_instance_valid(chat) or not chat.is_inside_tree() or _attachments.has(chat):
		return
	var field_value: Variant = chat.get("field")
	if not field_value is LineEdit:
		return
	var field := field_value as LineEdit
	var overlay: Control = OVERLAY.new()
	chat.add_child(overlay)
	var catcher := InputCatcher.new()
	catcher.mod = self
	catcher.chat = chat
	catcher.name = "ChatCommandsInput"
	chat.add_child(catcher)
	var dlg := ChatAttachment.new()
	dlg.chat = chat
	dlg.field = field
	dlg.overlay = overlay
	dlg.catcher = catcher
	dlg.chat_was_visible = bool(chat.get("visible"))
	dlg.original_submit = Callable(chat, "_submit")
	if dlg.original_submit.is_valid() and field.text_submitted.is_connected(dlg.original_submit):
		field.text_submitted.disconnect(dlg.original_submit)
	dlg.submit_cb = _on_submit.bind(chat)
	dlg.changed_cb = _on_text_changed.bind(chat)
	dlg.gui_cb = _on_field_gui_input.bind(chat)
	dlg.focus_cb = _on_focus_entered.bind(chat)
	dlg.exit_cb = _on_chat_tree_exiting.bind(chat)
	field.text_submitted.connect(dlg.submit_cb)
	field.text_changed.connect(dlg.changed_cb)
	field.gui_input.connect(dlg.gui_cb)
	field.focus_entered.connect(dlg.focus_cb)
	overlay.connect("accepted", _on_overlay_accepted.bind(chat))
	chat.tree_exiting.connect(dlg.exit_cb, CONNECT_ONE_SHOT)
	_attachments[chat] = dlg
	set_process(true)


func _detach_chat(chat: Variant, restore: bool) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null:
		return
	_attachments.erase(chat)
	if (
		is_instance_valid(dlg.chat)
		and dlg.exit_cb.is_valid()
		and dlg.chat.tree_exiting.is_connected(dlg.exit_cb)
	):
		dlg.chat.tree_exiting.disconnect(dlg.exit_cb)
	if is_instance_valid(dlg.field):
		var field: LineEdit = dlg.field
		if dlg.submit_cb.is_valid() and field.text_submitted.is_connected(dlg.submit_cb):
			field.text_submitted.disconnect(dlg.submit_cb)
		if restore and dlg.original_submit.is_valid() and field.is_inside_tree():
			if not field.text_submitted.is_connected(dlg.original_submit):
				field.text_submitted.connect(dlg.original_submit)
		if dlg.changed_cb.is_valid() and field.text_changed.is_connected(dlg.changed_cb):
			field.text_changed.disconnect(dlg.changed_cb)
		if dlg.gui_cb.is_valid() and field.gui_input.is_connected(dlg.gui_cb):
			field.gui_input.disconnect(dlg.gui_cb)
		if dlg.focus_cb.is_valid() and field.focus_entered.is_connected(dlg.focus_cb):
			field.focus_entered.disconnect(dlg.focus_cb)
	if is_instance_valid(dlg.catcher):
		dlg.catcher.queue_free()
	if is_instance_valid(dlg.overlay):
		if dlg.overlay.has_method("teardown"):
			dlg.overlay.call("teardown")
		else:
			dlg.overlay.queue_free()
	if _attachments.is_empty():
		set_process(false)


func _on_chat_tree_exiting(chat: Variant) -> void:
	_detach_chat(chat, false)


func _process(_delta: float) -> void:
	if _attachments.is_empty():
		set_process(false)
		return
	var enabled: bool = DEV.enabled()
	for chat: Variant in _attachments.keys():
		var dlg: ChatAttachment = _attachments.get(chat)
		if dlg == null or not is_instance_valid(dlg.chat) or not is_instance_valid(dlg.overlay):
			continue
		var chat_visible: bool = bool(dlg.chat.visible)
		if chat_visible and not dlg.chat_was_visible:
			dlg.overlay.call("reset_session")
			if enabled and is_instance_valid(dlg.field):
				_on_text_changed((dlg.field as LineEdit).text, chat)
		if not enabled or not chat_visible:
			if bool(dlg.overlay.call("suggestions_visible")):
				dlg.overlay.call("hide_suggestions")
		if chat_visible:
			_ensure_field_focus(dlg)
		dlg.chat_was_visible = chat_visible


# ------------------------------------------------------------------ input

## Called by the input catcher before the chat box's own _input: consume Esc only while the
## suggestion window is showing, so a second Esc closes the chat normally.
func _try_consume_escape(chat: Node) -> bool:
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null or not is_instance_valid(dlg.chat) or not is_instance_valid(dlg.overlay):
		return false
	if not dlg.chat.visible:
		return false
	if bool(dlg.overlay.call("suggestions_visible")):
		dlg.overlay.call("hide_suggestions")
		return true
	return false


func _dev_enabled() -> bool:
	return DEV.enabled()


## Position used to resolve relative coordinates: the chat's player body, then the console game
## player, then the origin.
func _position_for(chat: Node, console: Node) -> Vector3:
	if is_instance_valid(chat):
		var player_body: Variant = chat.get("player")
		if player_body is Node3D and is_instance_valid(player_body):
			return (player_body as Node3D).global_position
	if is_instance_valid(console):
		var game: Variant = console.get("game")
		if game is Node and is_instance_valid(game):
			var player: Variant = (game as Node).get("player")
			if player is Node3D and is_instance_valid(player):
				return (player as Node3D).global_position
	return Vector3.ZERO


## Starts a new command when '/' is pressed in an open chat box whose input is empty.
func _insert_slash(chat: Node) -> bool:
	if not is_instance_valid(chat) or not chat.visible:
		return false
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null:
		return false
	var field_value: Variant = dlg.field
	if not field_value is LineEdit:
		return false
	var field := field_value as LineEdit
	if not is_instance_valid(field) or not field.text.is_empty():
		return false
	if not field.is_inside_tree() or not field.is_visible_in_tree():
		return false
	field.grab_focus()
	if field.text.is_empty():
		_reopen_chat_focused(chat)
	field.text = "/"
	field.caret_column = field.text.length()
	_on_text_changed(field.text, chat)
	_refocus(dlg)
	return true


## Reopens the already-open chat box through its own base _close()/_open() in one frame.
## Only safe while the field is empty (base _open clears it); restores base focus/mouse/lock state.
func _reopen_chat_focused(chat: Node) -> bool:
	if not is_instance_valid(chat) or not chat.visible:
		return false
	var dlg: ChatAttachment = _attachments.get(chat)
	var field := _chat_field(dlg)
	if field == null or not field.text.is_empty():
		return false
	if not chat.has_method("_close") or not chat.has_method("_open"):
		return false
	chat.call("_close")
	var opened: Variant = chat.call("_open")
	if opened != true or not bool(chat.visible):
		return false
	dlg.chat_was_visible = true
	_ensure_field_focus(dlg)
	return true


## Opens chat for a '/' key press from gameplay with '/' already typed and suggestions refreshed.
func _open_with_slash(chat: Node) -> bool:
	if not is_instance_valid(chat) or not chat.has_method("_open"):
		return false
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null:
		return false
	var opened: Variant = chat.call("_open")
	if opened != true:
		return false
	dlg.chat_was_visible = true
	if is_instance_valid(dlg.overlay):
		dlg.overlay.call("reset_session")
	var field_value: Variant = dlg.field
	if not field_value is LineEdit:
		return true
	var field := field_value as LineEdit
	if not is_instance_valid(field):
		return true
	field.text = "/"
	field.caret_column = field.text.length()
	_on_text_changed(field.text, chat)
	_refocus(dlg)
	return true


func _on_focus_entered(chat: Node) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null or not is_instance_valid(chat):
		return
	_ensure_index(chat)


func _on_text_changed(_text: String, chat: Node) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if (
		dlg == null
		or not is_instance_valid(chat)
		or not is_instance_valid(dlg.field)
		or not is_instance_valid(dlg.overlay)
	):
		return
	var field: LineEdit = dlg.field
	if not chat.visible:
		dlg.overlay.call("hide_suggestions")
		return
	if not DEV.enabled() or not field.text.begins_with("/"):
		dlg.overlay.call("hide_suggestions")
		return
	_ensure_index(chat)


func _on_field_gui_input(event: InputEvent, chat: Node) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null or not is_instance_valid(dlg.field) or not is_instance_valid(dlg.overlay):
		return
	var field: LineEdit = dlg.field
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed:
			return
		var code: int = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		if code == KEY_TAB:
			if not key.echo:
				var value: String = str(dlg.overlay.call("accept_selected"))
				if not value.is_empty():
					_accept_value(chat, value)
				field.accept_event()
			return
		if code == KEY_ENTER or code == KEY_KP_ENTER:
			if not key.echo and bool(dlg.overlay.call("suggestions_visible")):
				if str(dlg.overlay.call("selected_kind")) == "command":
					var command_value: String = str(dlg.overlay.call("accept_selected"))
					if not command_value.is_empty():
						_accept_value(chat, command_value)
					field.accept_event()
			return
		if code == KEY_UP or code == KEY_DOWN:
			if bool(dlg.overlay.call("suggestions_visible")):
				dlg.overlay.call("move_selection", -1 if code == KEY_UP else 1)
				field.accept_event()
			return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		var is_wheel: bool = (
			mouse.button_index == MOUSE_BUTTON_WHEEL_UP
			or mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN
		)
		if (
			mouse.pressed
			and is_wheel
			and bool(dlg.overlay.call("suggestions_visible"))
			and field.is_inside_tree()
		):
			var rect: Rect2 = dlg.overlay.call("suggestions_global_rect")
			var pointer: Vector2 = field.get_viewport().get_mouse_position()
			if rect.has_point(pointer):
				dlg.overlay.call(
					"scroll_suggestions", -1 if mouse.button_index == MOUSE_BUTTON_WHEEL_UP else 1
				)
				field.accept_event()


func _on_overlay_accepted(value: String, chat: Node) -> void:
	_accept_value(chat, value)


func _accept_value(chat: Node, value: String) -> void:
	if value.is_empty():
		return
	var dlg: ChatAttachment = _attachments.get(chat)
	if dlg == null or not is_instance_valid(chat) or not is_instance_valid(dlg.field):
		return
	var field: LineEdit = dlg.field
	field.text = value
	field.caret_column = field.text.length()
	if chat.visible:
		field.grab_focus()
	if is_instance_valid(dlg.overlay):
		_on_text_changed(field.text, chat)


# ------------------------------------------------------------------ command index

func _current_console() -> Node:
	var settings := get_node_or_null("/root/Settings")
	if settings == null:
		return null
	var value: Variant = settings.get("debug_console")
	if not is_instance_valid(value):
		return null
	var console := value as Node
	if console == null or not console.has_method("execute"):
		return null
	return console


func _ensure_index(chat: Node) -> void:
	var console: Node = _current_console()
	if not is_instance_valid(console):
		_help_console_id = 0
		_help_entries = []
		_help_loaded = false
		_refresh_suggestions(chat)
		return
	var console_id: int = console.get_instance_id()
	if _help_loaded and _help_console_id == console_id:
		_refresh_suggestions(chat)
		return
	if _help_loading_id == console_id:
		_refresh_suggestions(chat)
		return
	if _help_console_id != console_id:
		_help_console_id = 0
		_help_entries = []
		_help_loaded = false
	_refresh_suggestions(chat)
	_help_loading_id = console_id
	var reply: String = str(await console.call("execute", "help"))
	if _help_loading_id == console_id:
		_help_loading_id = 0
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not is_instance_valid(console):
		return
	var current: Node = _current_console()
	if not is_instance_valid(current) or current.get_instance_id() != console_id:
		return
	_help_console_id = console_id
	_help_entries = COMMANDS.parse_help(reply, console)
	_help_loaded = true
	_refresh_all_suggestions()


func _refresh_all_suggestions() -> void:
	for chat: Variant in _attachments.keys():
		_refresh_suggestions(chat)


func _refresh_suggestions(chat: Node) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if (
		dlg == null
		or not is_instance_valid(chat)
		or not is_instance_valid(dlg.field)
		or not is_instance_valid(dlg.overlay)
	):
		return
	var field: LineEdit = dlg.field
	if not chat.visible or not DEV.enabled() or not field.text.begins_with("/"):
		dlg.overlay.call("hide_suggestions")
		return
	var console: Node = _current_console()
	if not is_instance_valid(console):
		dlg.overlay.call("hide_suggestions")
		return
	if not _help_loaded or _help_console_id != console.get_instance_id():
		dlg.overlay.call("hide_suggestions")
		return
	var rows: Array = COMMANDS.suggestions(
		_help_entries, field.text, console, _position_for(chat, console)
	)
	if rows.is_empty():
		dlg.overlay.call("hide_suggestions")
	else:
		dlg.overlay.call("set_suggestions", rows)


# ------------------------------------------------------------------ submit and execution

func _on_submit(text: String, chat: Node) -> void:
	var dlg: ChatAttachment = _attachments.get(chat)
	if (
		dlg == null
		or not is_instance_valid(chat)
		or not is_instance_valid(dlg.field)
		or not is_instance_valid(dlg.overlay)
	):
		return
	if not DEV.enabled() or not text.begins_with("/"):
		dlg.overlay.call("hide_suggestions")
		if dlg.original_submit.is_valid():
			dlg.original_submit.call(text)
		return
	var field: LineEdit = dlg.field
	var body: String = text.substr(1).strip_edges()
	var command: String = body.get_slice(" ", 0).to_lower()
	if body.is_empty():
		dlg.overlay.call("append_output", "Type a command after / (try /help).")
		_refocus(dlg)
	elif dlg.busy:
		dlg.overlay.call("append_output", "A command is still running.")
		_refocus(dlg)
	else:
		dlg.overlay.call("hide_suggestions")
		field.clear()
		var overridden: bool = COMMANDS.is_registered(command)
		if command == "clear" and not overridden:
			dlg.overlay.call("clear_output")
			_refocus(dlg)
		elif (command == "close" or command == "exit") and not overridden:
			dlg.refocus_seq += 1
			if chat.has_method("_close"):
				chat.call("_close")
		else:
			dlg.overlay.call("append_output", "> /" + body)
			var console: Node = _current_console()
			if not is_instance_valid(console):
				dlg.overlay.call("append_output", "Open a world first: commands act on it.")
				_refocus(dlg)
				return
			var position: Vector3 = _position_for(chat, console)
			dlg.busy = true
			var closed_chat: bool = false
			if command == "textures" and not overridden and chat.has_method("_close"):
				chat.call("_close")
				closed_chat = not chat.visible
				if closed_chat:
					dlg.refocus_seq += 1
			var reply_value: Variant = null
			if command == "help" and not overridden:
				if not _help_loaded or _help_console_id != console.get_instance_id():
					var help_reply: String = str(await console.call("execute", "help"))
					if is_instance_valid(console) and console.is_inside_tree():
						_help_console_id = console.get_instance_id()
						_help_entries = COMMANDS.parse_help(help_reply, console)
						_help_loaded = true
						_refresh_all_suggestions()
				reply_value = COMMANDS.help_text(_help_entries)
			else:
				reply_value = await COMMANDS.execute(_help_entries, body, console, position)
			if (
				not is_instance_valid(self)
				or not is_inside_tree()
				or not is_instance_valid(chat)
				or _attachments.get(chat) != dlg
			):
				return
			dlg.busy = false
			if is_instance_valid(dlg.overlay):
				var reply: String = str(reply_value) if reply_value != null else ""
				if reply.is_empty():
					var done: bool = is_instance_valid(console) and console.is_inside_tree()
					reply = "Done." if done else "Command cancelled."
				dlg.overlay.call("append_output", reply)
				if not closed_chat:
					_refocus(dlg)


## The chat field while this chat is open and visible, else null.
func _chat_field(dlg: ChatAttachment) -> LineEdit:
	if dlg == null or not is_instance_valid(self) or not is_inside_tree():
		return null
	var chat: Node = dlg.chat
	if not is_instance_valid(chat) or not chat.visible or _attachments.get(chat) != dlg:
		return null
	var field_value: Variant = dlg.field
	if not field_value is LineEdit:
		return null
	var field := field_value as LineEdit
	if not is_instance_valid(field) or not field.is_inside_tree() or not field.is_visible_in_tree():
		return null
	return field


## Keep keyboard focus on the chat field while chat is open so typing always goes to the chat box,
## not the autocomplete overlay or the game. Never steals focus from another text field.
func _ensure_field_focus(dlg: ChatAttachment) -> void:
	var field := _chat_field(dlg)
	if field == null:
		return
	var owner: Control = get_viewport().gui_get_focus_owner()
	if owner == field or owner is LineEdit or owner is TextEdit:
		return
	field.grab_focus()
	field.caret_column = field.text.length()


## Refocus the field using the base chat reopen when it is empty (e.g. just after a submitted
## command), then keep the non-destructive focus guard and deferred retry as fallback.
func _refocus(dlg: ChatAttachment) -> void:
	if dlg == null:
		return
	dlg.refocus_seq += 1
	var field := _chat_field(dlg)
	if field != null and field.text.is_empty():
		_reopen_chat_focused(dlg.chat)
	_ensure_field_focus(dlg)
	_deferred_refocus(dlg, dlg.refocus_seq)


func _deferred_refocus(dlg: ChatAttachment, seq: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if (
		not is_instance_valid(self)
		or not is_inside_tree()
		or dlg == null
		or dlg.refocus_seq != seq
	):
		return
	_ensure_field_focus(dlg)


# ------------------------------------------------------------------ helper classes

class ChatAttachment extends RefCounted:
	var chat: Node
	var field: LineEdit
	var overlay: Node
	var catcher: Node
	var original_submit: Callable
	var submit_cb: Callable
	var changed_cb: Callable
	var gui_cb: Callable
	var focus_cb: Callable
	var exit_cb: Callable
	var busy: bool = false
	var refocus_seq: int = 0
	var chat_was_visible: bool = false


class InputCatcher extends Node:
	var mod: Node
	var chat: Node

	func _input(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key == null or not key.pressed or key.echo:
			return
		if not is_instance_valid(mod) or not is_instance_valid(chat):
			return
		var code: int = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		if code == KEY_ESCAPE:
			if bool(mod.call("_try_consume_escape", chat)):
				get_viewport().set_input_as_handled()
			return
		var is_slash: bool = key.unicode == 47 or code == KEY_SLASH
		if chat.visible:
			_handle_visible_chat(key, is_slash)
			return
		_handle_hidden_chat(key, is_slash)

	func _handle_visible_chat(key: InputEventKey, is_slash: bool) -> void:
		if not is_slash:
			return
		if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return
		if not bool(mod.call("_dev_enabled")):
			return
		var field_value: Variant = chat.get("field")
		if not field_value is LineEdit:
			return
		var field := field_value as LineEdit
		if not is_instance_valid(field) or not field.text.is_empty():
			return
		if bool(mod.call("_insert_slash", chat)):
			get_viewport().set_input_as_handled()

	func _handle_hidden_chat(key: InputEventKey, is_slash: bool) -> void:
		if not is_slash:
			return
		if (
			key.ctrl_pressed
			or key.alt_pressed
			or key.meta_pressed
			or not bool(mod.call("_dev_enabled"))
			or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
		):
			return
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		if bool(mod.call("_open_with_slash", chat)):
			get_viewport().set_input_as_handled()
