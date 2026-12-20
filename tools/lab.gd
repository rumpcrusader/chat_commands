extends Node
## Chat Commands manual lab. Run with ./lab.sh; the session is written to last-run.log.
## Waits for a throwaway world and its desktop ChatBox, opens chat and types "/" so the
## autocomplete window is visible for manual checking. Leaving the lab world exits the game
## instead of returning to the skipped title.

const WORLD_WAIT_MS := 180000
const CHAT_WAIT_MS := 30000

var game: Node
var _world_entered: bool = false
var _quitting: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_watch_world_closed()
	_run.call_deferred()


func _watch_world_closed() -> void:
	var mods: Node = get_node_or_null("/root/Mods")
	if mods == null or not mods.has_signal("world_closed"):
		return
	var handler := Callable(self, "_on_world_closed")
	if not mods.is_connected("world_closed", handler):
		mods.connect("world_closed", handler)


func _exit_tree() -> void:
	var mods: Node = get_node_or_null("/root/Mods")
	var handler := Callable(self, "_on_world_closed")
	if mods != null and mods.is_connected("world_closed", handler):
		mods.disconnect("world_closed", handler)


func _on_world_closed(_closed: Node) -> void:
	if not _world_entered:
		return
	print("[chat-commands-lab] lab world closed; exiting the game")
	_quit(0)


func _quit(code: int) -> void:
	if _quitting:
		return
	_quitting = true
	var tree := get_tree()
	if tree != null:
		tree.quit.call_deferred(code)


func _run() -> void:
	if not await _wait_for_world():
		_quit(1)
		return
	_world_entered = true
	if not is_instance_valid(game) or not game.is_inside_tree():
		print("[chat-commands-lab] the world closed before chat could open; exiting")
		_quit(1)
		return
	var chat := await _wait_for_chat()
	if not is_instance_valid(chat) or not chat.is_inside_tree():
		_quit(1)
		return
	_open_chat(chat)
	await get_tree().process_frame
	if not is_instance_valid(chat) or not chat.is_inside_tree():
		if not _quitting:
			print("[chat-commands-lab] ChatBox closed before setup finished; exiting")
			_quit(1)
		return
	var field: Variant = chat.get("field")
	if field is LineEdit:
		var line := field as LineEdit
		line.text = "/"
		if line.has_signal("text_changed"):
			line.emit_signal("text_changed", "/")
		if line.is_inside_tree():
			line.grab_focus()
		_print_hints()
	else:
		print("[chat-commands-lab] ChatBox has no LineEdit field; cannot show autocomplete; exiting")
		_quit(1)


func _wait_for_world() -> bool:
	var deadline := Time.get_ticks_msec() + WORLD_WAIT_MS
	while Time.get_ticks_msec() < deadline:
		if not is_inside_tree():
			return false
		if not is_instance_valid(game):
			var scene := get_tree().current_scene
			if scene != null and scene.get("world_context") != null:
				game = scene
		if is_instance_valid(game) and game.is_inside_tree():
			var loading: bool = (
				game.get("title_active") == true
				or game.get_node_or_null("LoadingCover") != null
			)
			var has_player := is_instance_valid(game.get("player"))
			var has_world := is_instance_valid(game.get("world_context"))
			if not loading and has_player and has_world:
				return true
		await get_tree().process_frame
	print("[chat-commands-lab] the world did not become ready")
	return false


func _wait_for_chat() -> Node:
	var deadline := Time.get_ticks_msec() + CHAT_WAIT_MS
	while Time.get_ticks_msec() < deadline:
		if not is_inside_tree():
			return null
		if not is_instance_valid(game) or not game.is_inside_tree():
			print("[chat-commands-lab] the world closed while waiting for ChatBox")
			return null
		var chat: Node = game.get_node_or_null("ChatBox")
		if chat != null and is_instance_valid(chat) and chat.is_inside_tree():
			return chat
		await get_tree().process_frame
	print("[chat-commands-lab] ChatBox not found; desktop with AI enabled is required")
	return null


func _open_chat(chat: Node) -> void:
	if chat.has_method("_open"):
		chat.call("_open")
	elif "visible" in chat:
		chat.set("visible", true)


func _print_hints() -> void:
	print("[chat-commands-lab] ready")
	print("[chat-commands-lab] manual checks:")
	print("  autocomplete appears above chat for '/'")
	print("  type a prefix (e.g. /wea) to filter; Tab completes; Up/Down and mouse wheel scroll")
	print("  Esc closes autocomplete only; Esc again closes chat")
	print("  run /season summer and /weather clear; output appears above chat and chat stays open")
	print("  run /help to check mod commands are listed and suggested")
	print("  wheel over the output to scroll it; typing focus stays in chat")
	print("  leaving the lab world (Quit to title or closing the game) exits the game")
	print("  enable developer tools must be on; with it off '/hello' is ordinary chat")
