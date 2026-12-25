# opts_probe.gd — 子进程探针（opts_persistence_test 调用）：打印 opts_load 的 JSON。
extends SceneTree

const TitleUICls := preload("res://scripts/game/title_ui.gd")

func _initialize() -> void:
	print("OPTSPROBE " + JSON.stringify(TitleUICls.opts_load()))
	quit(0)