extends SceneTree
const ActionRig = preload("res://action_rig.gd")

func _initialize() -> void:
	call_deferred("test")

func test() -> void:
	var manifest: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
	var count := 0
	for entry in manifest:
		var packed := load(entry["scene"]) as PackedScene
		if packed == null:
			quit(1)
			return
		var model := packed.instantiate()
		root.add_child(model)
		var rig := ActionRig.new()
		root.add_child(rig)
		if not rig.bind(model) or rig.available_actions().size()!=11:
			push_error("Action mapping failed for "+entry["name"])
			quit(2)
			return
		for key in rig.available_actions():
			if not rig.perform(key):
				quit(3)
				return
			rig.player.advance(0.15)
			if not rig.player.is_playing():
				quit(4)
				return
		for clip in ["idle","walk","stroll"]:
			if not rig.play_clip(clip):
				quit(5)
				return
			rig.player.advance(0.15)
		# Explicit semantic remapping can substitute an existing animation.
		if not rig.bind(model,{"wave":"knock_door"}) or rig.clip_for("wave")!="knock_door":
			quit(6)
			return
		print("REUSABLE_RIG_OK ",entry["name"]," bones=",rig.skeleton.get_bone_count()," actions=",rig.available_actions().size())
		count+=1
		rig.free()
		model.free()
	print("CROSS_MODEL_OK ",count)
	quit(0 if count==2 else 7)
