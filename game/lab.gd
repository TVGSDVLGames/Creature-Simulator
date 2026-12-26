extends Node3D

var people: Array[Node3D] = []
var players: Array[AnimationPlayer] = []
var names: Array[String] = []
var choices: Array[StringName] = []
var active := 0
var clip_index := 0
var camera: Camera3D
var label: Label
var angle := 0.0
var rotate_on := false
var smoke := false
var elapsed := 0.0
func _ready() -> void:
	smoke = "--smoke" in OS.get_cmdline_user_args()
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#26313c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#d4e3f4")
	e.ambient_light_energy = 0.75
	env.environment = e
	add_child(env)
	for params in [[Vector3(-38,-35,0),Color("#ffe5cd"),1.4],[Vector3(-25,150,0),Color("#a9d2ff"),0.65]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = params[0]
		light.light_color = params[1]
		light.light_energy = params[2]
		light.shadow_enabled = true
		add_child(light)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 36
	var f := FileAccess.open("res://assets/manifest.json",FileAccess.READ)
	if f == null:
		get_tree().quit(1)
		return
	var manifest: Array = JSON.parse_string(f.get_as_text())
	for entry in manifest:
		var packed := load(entry["scene"]) as PackedScene
		if packed == null:
			get_tree().quit(2)
			return
		var person := packed.instantiate() as Node3D
		add_child(person)
		var anim := person.find_children("*","AnimationPlayer",true,false)
		var rig := person.find_children("*","Skeleton3D",true,false)
		if anim.is_empty() or rig.is_empty():
			push_error("Missing original rig or clips")
			get_tree().quit(3)
			return
		var ap := anim[0] as AnimationPlayer
		if ap.get_animation_list().size()<20:
			get_tree().quit(4)
			return
		people.append(person)
		players.append(ap)
		names.append(entry["name"])
		person.hide()
		print("HUMAN_OK ",entry["name"]," bones=",rig[0].get_bone_count()," clips=",ap.get_animation_list().size())
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var hud := VBoxContainer.new()
	hud.position=Vector2(22,20)
	canvas.add_child(hud)
	label=Label.new()
	label.add_theme_font_size_override("font_size",23)
	hud.add_child(label)
	var buttons := HBoxContainer.new()
	hud.add_child(buttons)
	for item in ["PREVIOUS MODEL","NEXT MODEL","PREVIOUS CLIP","NEXT CLIP","ORBIT"]:
		var button := Button.new()
		button.text=item
		button.custom_minimum_size=Vector2(140,50)
		buttons.add_child(button)
		button.pressed.connect(command.bind(item))
	select_person(0)
	update_camera()
	if smoke:
		# Exercise every model and every imported animation, advancing the original keys.
		for i in people.size():
			select_person(i)
			for clip in choices:
				players[i].play(clip)
				players[i].advance(0.12)
				if not players[i].is_playing():
					push_error("Animation did not play "+str(clip))
					get_tree().quit(5)
					return
		print("ALL_HUMANS_PLAYBACK_OK ",people.size())
		get_tree().quit(0)

func command(item: String) -> void:
	match item:
		"PREVIOUS MODEL": select_person(posmod(active-1,people.size()))
		"NEXT MODEL": select_person(posmod(active+1,people.size()))
		"PREVIOUS CLIP": play_index(posmod(clip_index-1,choices.size()))
		"NEXT CLIP": play_index(posmod(clip_index+1,choices.size()))
		"ORBIT": rotate_on=not rotate_on

func select_person(i: int) -> void:
	for j in people.size():
		people[j].visible=j==i
		players[j].stop()
	active=i
	choices.clear()
	for clip in players[i].get_animation_list():
		if str(clip).to_lower()!="reset":
			choices.append(clip)
	clip_index=0
	for k in choices.size():
		if str(choices[k]).to_lower()=="idle":
			clip_index=k
			break
	play_index(clip_index)

func play_index(i: int) -> void:
	clip_index=i
	var clip := choices[i]
	var ap := players[active]
	ap.get_animation(clip).loop_mode=Animation.LOOP_LINEAR
	ap.play(clip,0.18)
	label.text="WINTERWOOD  /  HUMAN ASSET LAB\n"+names[active]+"  |  "+str(clip)+"  |  "+str(choices.size())+" imported animations\nMicrosoft Rocketbox • original artist assets • 2K textures"

func update_camera() -> void:
	camera.position=Vector3(sin(angle)*3.8,1.6,cos(angle)*3.8)
	camera.look_at(Vector3(0,1,0))

func _process(delta: float) -> void:
	if rotate_on:
		angle+=delta*0.55
		update_camera()
	if "--capture" in OS.get_cmdline_user_args():
		elapsed+=delta
		if elapsed>1.5:
			get_viewport().get_texture().get_image().save_png("user://human-lab.png")
			get_tree().quit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_LEFT: command("PREVIOUS MODEL")
			KEY_RIGHT: command("NEXT MODEL")
			KEY_UP: command("NEXT CLIP")
			KEY_DOWN: command("PREVIOUS CLIP")
			KEY_SPACE: command("ORBIT")
