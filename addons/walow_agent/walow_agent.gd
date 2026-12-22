@tool
extends EditorPlugin

const KEY_PATH := "user://walow_agent_key.txt"
const MODEL_NAME := "gemini-2.5-flash"

var dock: VBoxContainer
var key_input: LineEdit
var prompt_input: TextEdit
var log_output: RichTextLabel
var run_button: Button
var http_req: HTTPRequest

func _enter_tree() -> void:
	dock = VBoxContainer.new()
	dock.name = "WALOW Agent"
	dock.custom_minimum_size = Vector2(280, 0)

	var title := Label.new()
	title.text = "WALOW Agent (Godot)"
	dock.add_child(title)

	key_input = LineEdit.new()
	key_input.placeholder_text = "Gemini API Key (يحفظ محلياً)"
	key_input.secret = true
	key_input.text = _load_key()
	key_input.text_changed.connect(_save_key)
	dock.add_child(key_input)

	prompt_input = TextEdit.new()
	prompt_input.placeholder_text = "صف ما تريد إضافته في المشهد الحالي..."
	prompt_input.custom_minimum_size = Vector2(0, 120)
	dock.add_child(prompt_input)

	run_button = Button.new()
	run_button.text = "بناء من الوصف"
	run_button.pressed.connect(_on_run_pressed)
	dock.add_child(run_button)

	log_output = RichTextLabel.new()
	log_output.custom_minimum_size = Vector2(0, 220)
	log_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_output.scroll_following = true
	dock.add_child(log_output)

	http_req = HTTPRequest.new()
	add_child(http_req)
	http_req.request_completed.connect(_on_request_completed)

	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)

func _exit_tree() -> void:
	if dock:
		remove_control_from_dock(dock)
		dock.queue_free()

func _load_key() -> String:
	if FileAccess.file_exists(KEY_PATH):
		return FileAccess.get_file_as_string(KEY_PATH).strip_edges()
	return ""

func _save_key(val: String) -> void:
	var f := FileAccess.open(KEY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(val.strip_edges())

func _log(msg: String) -> void:
	if log_output:
		log_output.append_text(msg + "\n")

func _on_run_pressed() -> void:
	var api_key := key_input.text.strip_edges()
	var desc := prompt_input.text.strip_edges()
	if api_key.is_empty():
		_log("[خطأ] أدخل مفتاح Gemini API أولاً.")
		return
	if desc.is_empty():
		_log("[خطأ] اكتب وصفاً للمشهد أو الميزة.")
		return

	var root := get_editor_interface().get_edited_scene_root()
	var scene_name := root.name if root else "None"
	var scene_tree_summary := _collect_tree(root, 0) if root else ""

	var system_prompt := """أنت وكيل بناء داخل محرك Godot. أعد JSON فقط بدون markdown.
الصيغة المطلوبة:
{
  "actions": [
    {"type": "create_node", "node_type": "Node3D", "name": "Player", "parent": "."},
    {"type": "write_script", "path": "res://player.gd", "content": "extends Node3D\\n"},
    {"type": "attach_script", "node_path": "Player", "script_path": "res://player.gd"}
  ],
  "summary": "ملخص قصير"
}
قواعد الأمان:
- لا تحذف ملفات أو عقد.
- استخدم أنواع عقد قياسية في Godot 4.
- اجعل السكربتات قصيرة وخالية من أخطاء الصياغة."""

	var user_payload := "المشهد الحالي: %s\nالشجرة:\n%s\nالطلب: %s" % [scene_name, scene_tree_summary, desc]

	var body := {
		"system_instruction": {"parts": [{"text": system_prompt}]},
		"contents": [{"parts": [{"text": user_payload}]}],
		"generationConfig": {"responseMimeType": "application/json"}
	}

	var url := "https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent?key=%s" % [MODEL_NAME, api_key.uri_encode()]
	var headers := ["Content-Type: application/json"]

	run_button.disabled = true
	_log("جاري إرسال الطلب للوكيل...")
	var err := http_req.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		run_button.disabled = false
		_log("[خطأ] فشل إرسال الطلب: %s" % str(err))

func _collect_tree(node: Node, depth: int) -> String:
	if node == null:
		return ""
	var indent := "  ".repeat(depth)
	var line := "%s- %s (%s)\n" % [indent, node.name, node.get_class()]
	for child in node.get_children():
		line += _collect_tree(child, depth + 1)
	return line

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	run_button.disabled = false
	if result != OK or response_code < 200 or response_code >= 300:
		_log("[خطأ] استجابة الشبكة: code=%d result=%d" % [response_code, result])
		return

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		_log("[خطأ] تعذر قراءة رد الـ API.")
		return

	var data: Dictionary = json.data
	var candidates: Array = data.get("candidates", [])
	if candidates.is_empty():
		_log("[خطأ] لا توجد نتائج في الرد.")
		return

	var parts: Array = candidates[0].get("content", {}).get("parts", [])
	if parts.is_empty():
		_log("[خطأ] الرد فارغ.")
		return

	var raw_text: String = parts[0].get("text", "")
	_apply_actions_json(raw_text)

func _apply_actions_json(raw_text: String) -> void:
	var cleaned := raw_text.strip_edges()
	if cleaned.begins_with("```"):
		cleaned = cleaned.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()

	var parser := JSON.new()
	if parser.parse(cleaned) != OK:
		_log("[خطأ] فشل تحليل JSON من النموذج.")
		_log(cleaned)
		return

	var plan: Dictionary = parser.data
	_log("الخطة: %s" % str(plan.get("summary", "")))

	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		_log("[تنبيه] افتح مشهداً أولاً لتطبيق العُقد.")
		return

	var actions: Array = plan.get("actions", [])
	for act in actions:
		if typeof(act) != TYPE_DICTIONARY:
			continue
		var act_type := str(act.get("type", ""))
		match act_type:
			"create_node":
				var node_type := str(act.get("node_type", "Node3D"))
				var node_name := str(act.get("name", "GeneratedNode"))
				var parent_path := str(act.get("parent", "."))
				var parent := root if parent_path == "." else root.get_node_or_null(parent_path)
				if parent == null:
					parent = root
				if ClassDB.class_exists(node_type) and ClassDB.can_instantiate(node_type):
					var n: Node = ClassDB.instantiate(node_type)
					n.name = node_name
					parent.add_child(n)
					n.owner = root
					_log("✔ أُضيفت عقدة: %s (%s)" % [node_name, node_type])
				else:
					_log("✖ نوع عقدة غير مدعوم: %s" % node_type)
			"write_script":
				var path := str(act.get("path", ""))
				var content := str(act.get("content", ""))
				if path.begins_with("res://") and path.ends_with(".gd"):
					var dir_path := path.get_base_dir()
					DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
					var f := FileAccess.open(path, FileAccess.WRITE)
					if f:
						f.store_string(content)
						_log("✔ كُتب سكربت: %s" % path)
			"attach_script":
				var node_path := str(act.get("node_path", "."))
				var script_path := str(act.get("script_path", ""))
				var target := root if node_path == "." else root.get_node_or_null(node_path)
				if target and ResourceLoader.exists(script_path):
					target.set_script(load(script_path))
					_log("✔ رُبط سكربت %s بـ %s" % [script_path, target.name])
			_:
				_log("• إجراء متجاهل: %s" % act_type)

	get_editor_interface().get_resource_filesystem().scan()
