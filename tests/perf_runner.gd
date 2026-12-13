extends Node
## Performance test: loads every level, lets it settle, then samples frame timings.
## Run perf_runner.tscn from the editor; writes res://tests/PERF_RESULTS.md.

const LEVELS := 16
const WARMUP_FRAMES := 60
const SAMPLE_FRAMES := 180
const BUDGET_MS := 1000.0 / 60.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var lines: Array[String] = []
	var passed := 0
	for i in range(1, LEVELS + 1):
		var level: Node = (load("res://levels/level_%02d.tscn" % i) as PackedScene).instantiate()
		level.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(level)
		for f in WARMUP_FRAMES:
			await get_tree().process_frame
		var worst_ms := 0.0
		var start := Time.get_ticks_usec()
		var last := start
		for f in SAMPLE_FRAMES:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			worst_ms = maxf(worst_ms, (now - last) / 1000.0)
			last = now
		var average_ms := (last - start) / 1000.0 / SAMPLE_FRAMES
		var ok := average_ms <= BUDGET_MS
		passed += int(ok)
		lines.append("| %d | %.1f | %.2f | %.2f | %s |" % [i, 1000.0 / average_ms, average_ms, worst_ms, "PASS" if ok else "FAIL"])
		level.queue_free()
		get_tree().paused = false
		await get_tree().process_frame

	var text := "# Performance results\n\nGodot %s, %s, %s\n\n%d of %d levels within %.1f ms\n\n| Level | Avg FPS | Avg frame ms | Worst frame ms | Result |\n| --- | --- | --- | --- | --- |\n%s\n" % [
		Engine.get_version_info().string, OS.get_name(), RenderingServer.get_video_adapter_name(), passed, LEVELS, BUDGET_MS, "\n".join(lines)]
	var file := FileAccess.open("res://tests/PERF_RESULTS.md", FileAccess.WRITE)
	file.store_string(text)
	file.close()
	print(text)
	get_tree().quit()
