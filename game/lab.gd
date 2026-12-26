extends Node3D

const WALK_SPEED := 1.05
const BRISK_SPEED := 1.65
const MAX_YARD := 10.5
var player: CharacterBody3D
var visual: Node3D
var anim: AnimationPlayer
var camera: Camera3D
var heading := PI
var pitch := 0.25
var zoom := 4.8
var camera_pos := Vector3.ZERO
var state_label: Label
var task_label: Label
var touch_dir := Vector2.ZERO
var move_test := Vector2.ZERO
var orbit_finger := -1
var move_finger := -1
var touch_origin := Vector2.ZERO
var joystick: Control
var stick: Panel
var sprint_touch := false
var interact_time := 0.0
var current_clip := ""
var checkpoints: Array[Vector3] = [Vector3(4,0,4),Vector3(-5,0,6),Vector3(-5,0,-5)]
var waypoint: Label3D
var checkpoint := 0
var total_travel := 0.0
var logged_move := false
var smoke := false
var elapsed := 0.0
var capture := false
var gamepad_action := false
var env_data: Dictionary

func _ready() -> void:
	smoke = "--smoke" in OS.get_cmdline_user_args()
	capture = "--capture" in OS.get_cmdline_user_args()
	var f := FileAccess.open("res://environment/manifest.json",FileAccess.READ)
	if f == null:
		get_tree().quit(1)
		return
	env_data = JSON.parse_string(f.get_as_text())
	setup_world()
	var mf := FileAccess.open("res://assets/manifest.json",FileAccess.READ)
	var models: Array = JSON.parse_string(mf.get_as_text())
	var packed := load(models[0]["scene"]) as PackedScene
	if packed == null:
		get_tree().quit(2)
		return
	player = CharacterBody3D.new()
	player.name = "Player"
	player.floor_snap_length = 0.3
	add_child(player)
	player.position = Vector3(0,0.08,-2)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.29
	capsule.height = 1.75
	collider.shape = capsule
	collider.position.y = 0.875
	player.add_child(collider)
	visual = packed.instantiate() as Node3D
	player.add_child(visual)
	var aps := visual.find_children("*","AnimationPlayer",true,false)
	var rigs := visual.find_children("*","Skeleton3D",true,false)
	if aps.is_empty() or rigs.is_empty():
		get_tree().quit(3)
		return
	anim = aps[0] as AnimationPlayer
	for clip in ["idle","walk","stroll","wave","knock_door"]:
		if not anim.has_animation(clip):
			push_error("Missing original clip "+clip)
			get_tree().quit(4)
			return
	for clip in anim.get_animation_list():
		if clip in [&"idle",&"walk",&"stroll",&"idle_breathe",&"idle_look_around"]:
			anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		else:
			anim.get_animation(clip).loop_mode = Animation.LOOP_NONE
	waypoint = Label3D.new()
	waypoint.text = "01  /  INSPECT"
	waypoint.font_size = 42
	waypoint.outline_size = 10
	waypoint.modulate = Color("#f9ca74")
	waypoint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	waypoint.no_depth_test = false
	waypoint.position = checkpoints[0]+Vector3(0,1.5,0)
	add_child(waypoint)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 58
	camera.near = 0.06
	camera.far = 100.0
	camera_pos = player.position + Vector3(0,2.8,-zoom)
	camera.position = camera_pos
	camera.look_at(player.position+Vector3(0,1.05,0))
	setup_ui()
	play_clip("idle",1.0)
	print("YARD_READY ",models[0]["name"]," bones=",rigs[0].get_bone_count()," clips=",anim.get_animation_list().size()," props=",env_data["props"].size())
	if smoke:
		await smoke_test()

func tex(entry: Dictionary) -> Texture2D:
	return load(entry["path"]) as Texture2D

func setup_world() -> void:
	var world := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = tex(env_data["sky"])
	sky.sky_material = panorama
	e.sky = sky
	e.background_mode = Environment.BG_SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.75
	e.reflected_light_source = Environment.REFLECTED_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = e
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-51,-35,0)
	sun.light_color = Color("#fff0d6")
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(48,48)
	floor.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex(env_data["floor"]["diff"])
	mat.normal_enabled = true
	mat.normal_texture = tex(env_data["floor"]["nor_gl"])
	mat.normal_scale = 0.9
	mat.roughness_texture = tex(env_data["floor"]["rough"])
	mat.roughness = 1.0
	mat.uv1_scale = Vector3(20,20,1)
	floor.material_override = mat
	add_child(floor)
	box_collider(Vector3(0,-0.2,0),Vector3(48,0.4,48))
	# Hand-placed artist meshes; no generated prop geometry.
	for i in range(5):
		place_prop("concrete_road_barrier_02",Vector3(-8+i*3.5,0,9.4),0.0)
	for i in range(4):
		place_prop("concrete_road_barrier_02",Vector3(-10,0,-7+i*4.3),PI/2)
		place_prop("concrete_road_barrier_02",Vector3(10,0,-7+i*4.3),PI/2)
	for p in [Vector3(-5,0,3),Vector3(-6.1,0,3.5),Vector3(5,0,-2),Vector3(5.9,0,-2.4)]:
		place_prop("barrel_03",p,0.4*p.x)
	for p in [Vector3(-5,0,7.5),Vector3(-6.4,0,7.5),Vector3(5,0,5.5),Vector3(-6.5,0,-6)]:
		place_prop("wooden_military_crate",p,0.15*p.x)
	for p in [Vector3(2.6,0,7.5),Vector3(3.8,0,7.5),Vector3(-4,0,-7.2)]:
		place_prop("plastic_crate_01",p,0.3*p.x)

func box_collider(pos: Vector3,size: Vector3) -> void:
	var b := StaticBody3D.new()
	add_child(b)
	b.position = pos
	var s := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	s.shape = shape
	b.add_child(s)

func place_prop(key: String,pos: Vector3,rot: float) -> void:
	var packed := load(env_data["props"][key]["scene"]) as PackedScene
	if packed == null:
		push_error("Failed original prop "+key)
		return
	var n := packed.instantiate() as Node3D
	add_child(n)
	n.position = pos
	n.rotation.y = rot
	var bound := AABB()
	var first := true
	for m in n.find_children("*","MeshInstance3D",true,false):
		var mesh := m as MeshInstance3D
		if mesh.mesh == null:
			continue
		var a: AABB = mesh.global_transform * mesh.get_aabb()
		bound = a if first else bound.merge(a)
		first = false
	if not first and bound.size.length_squared()>0.001:
		# Ground the source mesh without changing its geometry.
		n.position.y -= bound.position.y
		bound.position.y = 0
		box_collider(bound.get_center(),Vector3(maxf(bound.size.x,0.15),maxf(bound.size.y,0.2),maxf(bound.size.z,0.15)))

func play_clip(name: String,speed: float) -> void:
	if current_clip != name:
		current_clip = name
		anim.play(name,0.19,1.0)
	anim.speed_scale = speed

func setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var top := VBoxContainer.new()
	top.position = Vector2(22,18)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(top)
	var title := Label.new()
	title.text = "WINTERWOOD   /   INDUSTRIAL YARD"
	title.add_theme_font_size_override("font_size",25)
	title.add_theme_color_override("font_color",Color("#e6e0d4"))
	top.add_child(title)
	task_label = Label.new()
	task_label.add_theme_font_size_override("font_size",19)
	task_label.text = "Inspect checkpoint 01   •   Approach the marker and press E / ACTION"
	top.add_child(task_label)
	state_label = Label.new()
	state_label.add_theme_font_size_override("font_size",15)
	top.add_child(state_label)
	var pad := Control.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	pad.position = Vector2(35,520)
	pad.size = Vector2(170,170)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(pad)
	joystick = pad
	var outer := Panel.new()
	outer.size = Vector2(146,146)
	outer.position = Vector2(12,12)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06,0.09,0.11,0.56)
	sb.border_color = Color(0.85,0.88,0.9,0.5)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(73)
	outer.add_theme_stylebox_override("panel",sb)
	pad.add_child(outer)
	stick = Panel.new()
	stick.size = Vector2(58,58)
	stick.position = Vector2(56,56)
	stick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var knob := StyleBoxFlat.new()
	knob.bg_color = Color(0.65,0.72,0.78,0.7)
	knob.set_corner_radius_all(29)
	stick.add_theme_stylebox_override("panel",knob)
	pad.add_child(stick)
	var right := VBoxContainer.new()
	right.position = Vector2(1080,470)
	layer.add_child(right)
	for item in ["ACTION","BRISK","CAMERA","RESET"]:
		var b := Button.new()
		b.text = item
		b.custom_minimum_size = Vector2(155,49)
		b.add_theme_font_size_override("font_size",18)
		b.pressed.connect(command.bind(item))
		right.add_child(b)
	var hint := Label.new()
	hint.position = Vector2(220,674)
	hint.text = "WASD / arrows • Shift brisk walk • E action • Q/R orbit • Gamepad supported"
	hint.add_theme_font_size_override("font_size",15)
	layer.add_child(hint)

func command(item: String) -> void:
	match item:
		"ACTION": do_action()
		"BRISK": sprint_touch = not sprint_touch
		"CAMERA": heading += PI
		"RESET":
			player.position = Vector3(0,0.08,-2)
			player.velocity = Vector3.ZERO
			checkpoint = 0
			waypoint.show()
			waypoint.position = checkpoints[0]+Vector3(0,1.5,0)
			waypoint.text = "01  /  INSPECT"
			task_label.text = "Inspect checkpoint 01"
			interact_time = 0.0

func do_action() -> void:
	if player == null or interact_time>0:
		return
	if checkpoint<checkpoints.size() and player.position.distance_to(checkpoints[checkpoint])<1.7:
		play_clip("wave",1.0)
		interact_time = anim.get_animation("wave").length
		checkpoint += 1
		if checkpoint == checkpoints.size():
			waypoint.hide()
			task_label.text = "PATROL COMPLETE   /   Explore freely or reset"
			print("PATROL_COMPLETE")
		else:
			waypoint.position = checkpoints[checkpoint]+Vector3(0,1.5,0)
			waypoint.text = "%02d  /  INSPECT" % (checkpoint+1)
			task_label.text = "Inspect checkpoint %02d" % (checkpoint+1)
	else:
		play_clip("wave",1.0)
		interact_time = anim.get_animation("wave").length

func input_vector() -> Vector2:
	var d := touch_dir
	d.x += float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
	d.y += float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var j := pads[0]
		var v := Vector2(Input.get_joy_axis(j,JOY_AXIS_LEFT_X),Input.get_joy_axis(j,JOY_AXIS_LEFT_Y))
		if v.length()>0.2:
			d += v
	d += move_test
	return d.limit_length()

func _physics_process(delta: float) -> void:
	if player == null or anim == null:
		return
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var j := pads[0]
		var axis := Input.get_joy_axis(j,JOY_AXIS_RIGHT_X)
		if absf(axis)>0.18:
			heading -= axis*delta*2.0
		var pressed := Input.is_joy_button_pressed(j,JOY_BUTTON_A)
		if pressed and not gamepad_action:
			do_action()
		gamepad_action = pressed
	heading += (float(Input.is_physical_key_pressed(KEY_Q))-float(Input.is_physical_key_pressed(KEY_R)))*delta*1.7
	var d := input_vector()
	var fwd := Vector3(-sin(heading),0,-cos(heading))
	var right := Vector3(cos(heading),0,-sin(heading))
	var wish := (right*d.x-fwd*d.y).limit_length()
	var brisk := sprint_touch or Input.is_physical_key_pressed(KEY_SHIFT)
	var speed := BRISK_SPEED if brisk else WALK_SPEED
	var target := wish*speed
	interact_time = maxf(0.0,interact_time-delta)
	if interact_time>0 and d.length()>0.1:
		interact_time = 0.0
	if interact_time>0:
		target = Vector3.ZERO
	player.velocity.x = move_toward(player.velocity.x,target.x,delta*6.0)
	player.velocity.z = move_toward(player.velocity.z,target.z,delta*6.0)
	player.velocity.y = -0.1 if player.is_on_floor() else player.velocity.y-delta*9.8
	var before := player.position
	player.move_and_slide()
	player.position.x = clampf(player.position.x,-MAX_YARD,MAX_YARD)
	player.position.z = clampf(player.position.z,-MAX_YARD,MAX_YARD)
	if player.position.y < -4:
		player.position = Vector3(0,0.08,-2)
	var actual := Vector2(player.position.x-before.x,player.position.z-before.z).length()/maxf(delta,0.001)
	total_travel += player.position.distance_to(before)
	if total_travel>0.7 and not logged_move:
		logged_move = true
		print("CONTROLLER_MOVE_OK")
	if wish.length_squared()>0.02:
		visual.rotation.y = lerp_angle(visual.rotation.y,atan2(wish.x,wish.z),minf(delta*9.0,1))
	if interact_time<=0:
		if actual>0.08:
			var clip := "stroll" if actual<0.8 else "walk"
			play_clip(clip,clampf(actual/(0.69 if clip=="stroll" else 1.01),0.45,1.8))
		else:
			play_clip("idle",1.0)
	var pivot := player.position+Vector3(0,1.25,0)
	var offset := Vector3(sin(heading)*cos(pitch)*zoom,sin(pitch)*zoom+0.5,cos(heading)*cos(pitch)*zoom)
	var desired := pivot+offset
	var query := PhysicsRayQueryParameters3D.create(pivot,desired)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		desired = hit.position+hit.normal*0.2
	camera_pos = camera_pos.lerp(desired,minf(delta*9,1))
	camera.position = camera_pos
	camera.look_at(pivot)
	state_label.text = "%s  /  %.1f m/s   •   %d / 3 checkpoints" % [current_clip,actual,checkpoint]

func _input(event: InputEvent) -> void:
	if player==null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.x<245 and event.position.y>470 and move_finger<0:
				move_finger = event.index
				touch_origin = Vector2(120,605)
				touch_dir = ((event.position-touch_origin)/62.0).limit_length()
			elif event.position.x>300 and event.position.x<1060 and orbit_finger<0:
				orbit_finger = event.index
		else:
			if event.index==move_finger:
				move_finger=-1
				touch_dir=Vector2.ZERO
			if event.index==orbit_finger:
				orbit_finger=-1
	elif event is InputEventScreenDrag:
		if event.index==move_finger:
			touch_dir=((event.position-touch_origin)/62.0).limit_length()
		elif event.index==orbit_finger:
			heading -= event.relative.x*0.006
			pitch = clampf(pitch+event.relative.y*0.004,0.05,0.65)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		heading -= event.relative.x*0.006
		pitch = clampf(pitch+event.relative.y*0.004,0.05,0.65)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_E:
		do_action()
	if stick != null:
		stick.position=Vector2(56,56)+touch_dir*46

func _process(delta: float) -> void:
	if capture:
		elapsed += delta
		if elapsed>1.7:
			get_viewport().get_texture().get_image().save_png("user://yard.png")
			get_tree().quit()

func smoke_test() -> void:
	await get_tree().physics_frame
	var start := player.position
	move_test = Vector2(0,-1)
	for i in range(100):
		await get_tree().physics_frame
	move_test = Vector2.ZERO
	if player.position.distance_to(start)<0.5 or not anim.has_animation("walk"):
		push_error("Movement test failed")
		get_tree().quit(5)
		return
	do_action()
	if current_clip!="wave":
		get_tree().quit(6)
		return
	print("YARD_SMOKE_OK movement, skeletal locomotion, action")
	get_tree().quit(0)
