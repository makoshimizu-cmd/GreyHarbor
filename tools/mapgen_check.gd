extends SceneTree
## 开发者自检：批量生成随机地图，检查出生点/撤离点/搜刮点是否落在墙里，以及基础数量。

func _init() -> void:
	var bad := 0
	var bad_seeds: Array = []
	for i in 24:
		var layout := MapData.generate(1000 + i * 7919, i % 2)
		var walls: Array = layout["walls"]
		var spawn: Vector2 = layout["spawn"]
		var extract: Vector2 = layout["extract"]
		var inside_wall_spawn := _inside_wall(spawn, walls)
		var inside_wall_extract := _inside_wall(extract, walls)
		var loot_in_wall := 0
		for s in layout["loot_spots"]:
			if _inside_wall(s["pos"], walls):
				loot_in_wall += 1
		var enemy_in_wall := 0
		for s2 in layout["enemy_spots"]:
			if _inside_wall(s2["pos"], walls):
				enemy_in_wall += 1
		var no_door := 0
		for b in layout["buildings"]:
			if not _has_door(b["rect"], walls):
				no_door += 1
		var boss_in_wall := _inside_wall(layout["boss_pos"], walls)
		var ok := not inside_wall_spawn and not inside_wall_extract and no_door == 0 and not boss_in_wall \
			and loot_in_wall == 0 and enemy_in_wall == 0
		if not ok:
			bad += 1
			bad_seeds.append(int(layout["seed"]))
		print("seed=%d plots=%d buildings=%d walls=%d loot=%d enemies=%d spawn=%s extract=%s boss_wall=%s no_door=%d loot_wall=%d enemy_wall=%d ok=%s" % [
			int(layout["seed"]), 20, layout["buildings"].size(), walls.size(),
			layout["loot_spots"].size(), layout["enemy_spots"].size(),
			str(inside_wall_spawn), str(inside_wall_extract), str(boss_in_wall), no_door, loot_in_wall, enemy_in_wall, str(ok)
		])
	print("BAD ", bad, " seeds=", bad_seeds)
	quit(1 if bad > 0 else 0)   # 有失败必须非零退出：外部脚本/流水线可感知

func _inside_wall(p: Vector2, walls: Array) -> bool:
	for w in walls:
		if (w as Rect2).grow(-2.0).has_point(p):
			return true
	return false

func _has_door(rect: Rect2, walls: Array) -> bool:
	# 沿四条边采样，如果某条边有一个 60px 以上的缺口，认为有门
	var sides := [
		[rect.position, Vector2(rect.size.x, 0)],
		[rect.position + Vector2(0, rect.size.y), Vector2(rect.size.x, 0)],
		[rect.position, Vector2(0, rect.size.y)],
		[rect.position + Vector2(rect.size.x, 0), Vector2(0, rect.size.y)],
	]
	for s in sides:
		var origin: Vector2 = s[0]
		var dir: Vector2 = s[1]
		var run := 0.0
		var best := 0.0
		var length := dir.length()
		if length < 1.0:
			continue
		var step := 6.0
		var n := int(length / step)
		for i in n:
			var p := origin + dir.normalized() * (i * step)
			if _inside_wall(p, walls):
				run = 0.0
			else:
				run += step
				best = maxf(best, run)
		if best > 70.0:
			return true
	return false
