extends SceneTree
## 失败分支自检：注入一个必然落在墙内的搜刮点，走与 mapgen_check 相同的判定，
## 应判 ok=false 并以非零退出——验证判定与退出码的失败路径真的能触发。

func _init() -> void:
	var layout := MapData.generate(1000, 0)
	var walls: Array = layout["walls"]
	var p: Vector2 = (walls[0] as Rect2).grow(-2.0).get_center()
	var loot_in_wall := 0
	for s in layout["loot_spots"]:
		if _inside_wall(s["pos"], walls):
			loot_in_wall += 1
	loot_in_wall += 1 if _inside_wall(p, walls) else 0   # 注入的已知墙内点
	var enemy_in_wall := 0
	for s2 in layout["enemy_spots"]:
		if _inside_wall(s2["pos"], walls):
			enemy_in_wall += 1
	var inside_wall_spawn := _inside_wall(layout["spawn"], walls)
	var inside_wall_extract := _inside_wall(layout["extract"], walls)
	var boss_in_wall := _inside_wall(layout["boss_pos"], walls)
	var ok := not inside_wall_spawn and not inside_wall_extract and not boss_in_wall \
		and loot_in_wall == 0 and enemy_in_wall == 0
	print("FAILTEST injected_wall_loot=%s loot_wall=%d ok=%s 期望 ok=false" % [str(p), loot_in_wall, str(ok)])
	quit(0 if ok else 1)

func _inside_wall(p: Vector2, walls: Array) -> bool:
	for w in walls:
		if (w as Rect2).grow(-2.0).has_point(p):
			return true
	return false
