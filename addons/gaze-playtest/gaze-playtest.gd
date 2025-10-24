extends Node

var _project_token: String = ""
var _flush_interval: float = 5.0
var _auto_flush: bool = true
var _initialized: bool = false
var _buffer: Array = []
var _semaphore: Semaphore = Semaphore.new()
var _session_file_path: String = ""
var _http_request: HTTPRequest = null
var _last_flush_time: float = 0.0

class SessionEntry:
	var type: String;
	var message: String;
	var timestamp: String;
	var meta: Dictionary;

func init(project_token: String = "", flush_interval: float = 5.0, auto_flush: bool = false):
	if _initialized:
		return
	
	_project_token = project_token
	_flush_interval = flush_interval
	_auto_flush = auto_flush
	
	var _dir = "user://gaze-playtest-logs"
	var dir = DirAccess.open("user://")
	if dir and not dir.dir_exists(_dir):
		dir.make_dir_recursive(_dir)
	
	var session_id = "gaze_%s_%s" % [
		OS.get_unique_id().sha256_text().substr(0, 8),
		Time.get_datetime_string_from_system().replace(":", "").replace("-", "")
	]

	_session_file_path = "%s/gaze_session_%s.jsonl" % [_dir, session_id]
	
	var file = FileAccess.open(_session_file_path, FileAccess.WRITE)
	if file:
		file.close()
	else:
		push_error("Gaze playtest: Failed to create log file: %s" % _session_file_path)

	_initialized = true
	_last_flush_time = Time.get_ticks_msec() / 1000.0
	
	_sdk_log("session_start", {
		"platform": "Godot",
		"version": Engine.get_version_info().string
	})
	
func log_message(message: String, meta = null): _log("message", message, meta)
func log_event(message: String, meta = null): _log("event", message, meta)
func log_input(message: String, meta = null): _log("input", message, meta)
func log_system(message: String, meta = null): _log("system", message, meta)

func save() -> void: 
	if not _initialized:
		return
		
	_sdk_log("session_end")
	_flush()
	print("Gaze: Session saved → %s" % _session_file_path)

func upload() -> void:
	if not _initialized:
		return
	
	if _project_token.is_empty():
		push_error("Gaze playtest: Project token required for upload")
		return
	
	_sdk_log("session_end")
	_flush()
	_upload_file()

func _sdk_log(message: String, meta = null): _log("gaze", message, meta)

func _log(type: String, message: String, meta):
	if not _initialized:
		push_error("Gaze playtest: You need to initialized GazePlaytest")
	
	var entry = SessionEntry.new()
	entry.type = type
	entry.message = message
	entry.timestamp = _iso_now()
	entry.meta = _normalize_meta(meta)
	
	_semaphore.wait()
	_buffer.append(entry)
	_semaphore.post()
	
func _ready() -> void:
	_http_request = HTTPRequest.new()
	add_child(_http_request)
	_http_request.request_completed.connect(_on_request_completed)
		
func _process(delta: float) -> void:
	if not _auto_flush or not _initialized:
		return
		
	var now = Time.get_ticks_msec() / 1000.0
	if now - _last_flush_time >= _flush_interval:
		_flush()

func _flush():
	if _buffer.is_empty():
		return
	
	_semaphore.wait()
	var copy = _buffer.duplicate()
	_buffer.clear()
	_semaphore.post()
	
	var file = FileAccess.open(_session_file_path, FileAccess.READ_WRITE)
	if not file:
		push_error("Gaze Playtest: Cannot open file for writing")
	
	file.seek_end()
	for entry in copy:
		var json_obj = {
			"type": entry.type,
			"message": _escape(entry.message),
			"timestamp": entry.timestamp,
			"meta": entry.meta
		}
		file.store_line(JSON.stringify(json_obj))
	file.close()

func _on_request_completed(result, response_code, _headers, body):
	if result != HTTPRequest.RESULT_SUCCESS:
		push_error("Gaze Playtest: Upload failed")
	
	var response = body.get_string_from_utf8()
	if response_code >= 200 and response_code < 300:
		print("Gaze Playtest: Upload success: %s" % response)
	else: 
		push_error("Gaze Playtest: Upload failed: %s" % response)
	
func _upload_file():
	var file = FileAccess.open(_session_file_path, FileAccess.READ)
	if not file:
		push_error("Gaze Playtest: Cannot open file for upload")
		return
		
	var content = file.get_as_text()
	file.close()
	
	var headers = [
		"Authorization: Bearer %s" % _project_token,
		"Content-Type: application/jsonl"
	]
	
	var err = _http_request.request(
		"https://fine-crane-840.convex.site/upload",
		headers,
		HTTPClient.METHOD_POST,
		content
	)
	
	if err != OK: 
		push_error("Gaze Playtest: Failed to start uploading")
		
func _normalize_meta(meta) -> Dictionary:
	if meta == null: return {}
	if meta is Dictionary: return meta
	if meta is String: return { "raw": meta }
	var json = JSON.stringify(meta)
	return JSON.parse_string(json) if JSON.parse_string(json) else { "error": "invalid_meta" }

func _iso_now() -> String:
	return Time.get_datetime_string_from_system(true, true) + "Z"

func _escape(s: String) -> String:
	return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\r", "\\r")
