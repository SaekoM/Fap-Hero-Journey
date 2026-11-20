class_name PackCopy
extends RefCounted

## Copies a journey's files into a package file on a thread of its own, so the app keeps drawing while
## gigabytes of video are written. Copying on the app's main thread froze it each time Windows' write
## cache filled and a write had to wait for the drive.
##
## The thread only reads the source files and writes the package; it touches no node, autoload or scene.
## The main thread starts it (start), asks how far it has got (copied_bytes) and whether it is still
## going (is_running), may ask it to stop (cancel), and takes the result (finish). Nothing else uses
## `package` meanwhile.
##
## A copy that is running is kept in a list of its own until it is finished, so it can't be freed while
## its thread still writes. Closing the app mid-copy stops every copy and deletes its unfinished package
## (stop_all, from MediaPoolService's close handling); the export waiting on it never resumes.
##
## JourneyPackager._write_pack is the only user.

const CHUNK: int = 8 * 1024 * 1024  # bytes moved per read and write

# Every copy whose thread has been started and not yet finished.
static var _running: Array[PackCopy] = []

var _package: FileAccess
var _package_path: String  # the package's file, deleted when the app closes before the copy is done
var _entries: Array  # [{rel, abs, size}]
var _mutex: Mutex = Mutex.new()
var _copied_bytes: int = 0
var _cancel_wanted: bool = false
var _thread: Thread = null
var _result: Dictionary = {}


func _init(package: FileAccess, entries: Array, package_path: String = "") -> void:
	_package = package
	_entries = entries
	_package_path = package_path


# Starts the copy on a thread of its own. OK, or the error the thread could not be started with.
func start() -> Error:
	_thread = Thread.new()
	var started: Error = _thread.start(run)
	if started == OK:
		_running.append(self)
	return started


func is_running() -> bool:
	return _thread != null and _thread.is_alive()


# Waits for the thread and gives its result (run's). Called once the copy is no longer running, or to
# stop the app; a second call gives the same result.
func finish() -> Dictionary:
	if _thread != null:
		_result = _thread.wait_to_finish()
		_thread = null
		_running.erase(self)
	return _result


# The app is closing: every running copy is stopped and waited for, and its unfinished package deleted.
static func stop_all() -> void:
	for copy: PackCopy in _running.duplicate():
		copy.cancel()
		copy.finish()
		copy._package.close()
		if copy._package_path != "":
			DirAccess.remove_absolute(copy._package_path)


# How many bytes have been copied so far. Called from the main thread while the copy runs.
func copied_bytes() -> int:
	_mutex.lock()
	var copied: int = _copied_bytes
	_mutex.unlock()
	return copied


# Asks the copy to stop after the piece it is writing. Called from the main thread.
func cancel() -> void:
	_mutex.lock()
	_cancel_wanted = true
	_mutex.unlock()


func _is_cancelled() -> bool:
	_mutex.lock()
	var cancelled: bool = _cancel_wanted
	_mutex.unlock()
	return cancelled


# The thread's work. Appends every entry's bytes to the package at its current position and returns
# {ok, error, cancelled, files}: `files` is [{name, offset, size}] for the package's index, the size being
# what was written. A source file that can't be opened is skipped (it vanished mid-export); a write that
# fails stops the copy, since the package would be incomplete.
func run() -> Dictionary:
	var files: Array = []
	for entry: Dictionary in _entries:
		if _is_cancelled():
			return {"ok": false, "error": "cancelled", "cancelled": true, "files": files}
		var source: FileAccess = FileAccess.open(str(entry["abs"]), FileAccess.READ)
		if source == null:
			continue
		var offset: int = _package.get_position()
		var remaining: int = int(entry["size"])
		while remaining > 0:
			if _is_cancelled():
				source.close()
				return {"ok": false, "error": "cancelled", "cancelled": true, "files": files}
			var piece: PackedByteArray = source.get_buffer(mini(CHUNK, remaining))
			if piece.is_empty():
				break  # the file is shorter than it was measured: it shrank while being packed
			if not _package.store_buffer(piece):
				source.close()
				return {
					"ok": false,
					"error": "Could not write the package (is the drive full?).",
					"cancelled": false,
					"files": files,
				}
			remaining -= piece.size()
			_mutex.lock()
			_copied_bytes += piece.size()
			_mutex.unlock()
		source.close()
		# The size is what was written, not what the file was measured at: a file that shrank while it
		# was being packed would otherwise be listed as reaching past the end of the stored files.
		files.append(
			{"name": str(entry["rel"]), "offset": offset, "size": _package.get_position() - offset}
		)
	return {"ok": true, "error": "", "cancelled": false, "files": files}
