extends SceneTree
## headless 测试入口：
##   godot --headless --path . --script res://tests/run_tests.gd
## 退出码 0 = 全部通过，1 = 有失败。

const TEST_SCRIPTS := [
	"res://tests/test_geometry.gd",
	"res://tests/test_network.gd",
	"res://tests/test_editor.gd",
	"res://tests/test_routing.gd",
	"res://tests/test_planning.gd",
	"res://tests/test_blueprints.gd",
	"res://tests/test_service_plans.gd",
	"res://tests/test_simulation.gd",
	"res://tests/test_upgrades.gd",
	"res://tests/test_water.gd",
	"res://tests/test_terrain.gd",
	"res://tests/test_detours.gd",
	"res://tests/test_audio.gd",
	"res://tests/test_profile.gd",
	"res://tests/test_modes.gd",
	"res://tests/test_cities.gd",
	"res://tests/test_city_dynamics.gd",
	"res://tests/test_campaign.gd",
	"res://tests/test_map_editor.gd",
	"res://tests/test_cloud.gd",
	"res://tests/test_community.gd",
	"res://tests/test_account.gd",
	"res://tests/test_live_dispatch.gd",
	"res://tests/test_fleet.gd",
	"res://tests/test_stock.gd",
	"res://tests/test_loops.gd",
	"res://tests/test_motion.gd",
	"res://tests/test_legacy.gd",
	"res://tests/test_story.gd",
	"res://tests/test_tutorial.gd",
	"res://tests/test_development.gd",
	"res://tests/test_urban.gd",
	"res://tests/test_run_config.gd",
	"res://tests/test_dispatch.gd",
	"res://tests/test_workshop.gd",
	"res://tests/test_gallery.gd",
	"res://tests/test_presentation.gd",
	"res://tests/test_typography.gd",
	"res://tests/test_operations.gd",
]


func _initialize() -> void:
	var harness := TestHarness.new()
	for path in TEST_SCRIPTS:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			harness.section(path)
			harness.check(false, "无法加载测试脚本")
			continue
		if not script.has_method("run"):
			harness.section(path)
			harness.check(false, "测试入口缺失")
			continue
		script.run(harness)
	print("")
	if harness.failures.is_empty():
		print("TESTS PASSED (%d checks)" % harness.checks)
		quit(0)
	else:
		for failure in harness.failures:
			print("FAIL ", failure)
		print("TESTS FAILED (%d failures / %d checks)" % [harness.failures.size(), harness.checks])
		quit(1)
