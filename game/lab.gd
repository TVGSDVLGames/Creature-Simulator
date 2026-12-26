extends Node3D

const ActionRig = preload("res://action_rig.gd")
const WALK_SPEED := 1.05
const BRISK_SPEED := 1.65
const MAX_YARD := 10.5
var player: CharacterBody3D
var visual: Node3D
var anim: AnimationPlayer
var rig: Node
var action_picker: OptionButton
var action_button: Button
var walk_button: Button
var input_root: Control
var action_names: Array[String] = []
var action_index := 0
var active_action := ""
var mouse_move := false
var mouse_orbit := false
var capture_mode := "" 
var action_log := {}
var was_moving := false
var camera: Camera3D
var heading := PI
var pitch := 0.22
var zoom := 3.8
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
	rig = ActionRig.new()
	add_child(rig)
	if not rig.bind(visual):
		push_error("Missing compatible skeleton or animations")
		get_tree().quit(4)
		return
	action_names = rig.available_actions()
	if action_names.size() < 8:
		push_error("Incomplete action library")
		get_tree().quit(4)
		return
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
	select_action(0)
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
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#c3cbd6")
	e.ambient_light_energy = 0.42
	e.background_energy_multiplier = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = e
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-51,-35,0)
	sun.light_color = Color("#fff0d6")
	sun.light_energy = 0.78
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(48,48)
	floor.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex(env_data["floor"]["diff"])
	mat.albedo_color = Color(0.48,0.48,0.48)
	mat.normal_enabled = true
	mat.normal_texture = tex(env_data["floor"]["nor_gl"])
	mat.normal_scale = 0.55
	mat.roughness_texture = tex(env_data["floor"]["rough"])
	mat.roughness = 1.0
	mat.uv1_scale = Vector3(12,12,1)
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
	if rig.play_clip(name,speed):
		current_clip = name

func panel_style(color: Color,radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color=color
	sb.set_corner_radius_all(radius)
	sb.border_color=Color(0.8,0.86,0.9,0.58)
	sb.set_border_width_all(1)
	return sb

func setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	input_root = Control.new()
	layer.add_child(input_root)
	input_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	input_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := VBoxContainer.new()
	top.position = Vector2(24,20)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_root.add_child(top)
	var title := Label.new()
	title.text = "WINTERWOOD   /   CIVILIAN SANDBOX"
	title.add_theme_font_size_override("font_size",25)
	top.add_child(title)
	task_label = Label.new()
	task_label.add_theme_font_size_override("font_size",18)
	task_label.text = "Walk to a checkpoint, or try the action library."
	top.add_child(task_label)
	state_label = Label.new()
	state_label.add_theme_font_size_override("font_size",16)
	top.add_child(state_label)
	for lab in [title,task_label,state_label]:
		lab.mouse_filter=Control.MOUSE_FILTER_IGNORE
		lab.add_theme_color_override("font_shadow_color",Color.BLACK)
		lab.add_theme_constant_override("shadow_offset_x",2)
		lab.add_theme_constant_override("shadow_offset_y",2)
	joystick = Control.new()
	input_root.add_child(joystick)
	joystick.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	joystick.offset_left = 28
	joystick.offset_top = -202
	joystick.offset_right = 218
	joystick.offset_bottom = -12
	joystick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var outer := Panel.new()
	outer.position=Vector2(8,8)
	outer.size=Vector2(174,174)
	outer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	outer.add_theme_stylebox_override("panel",panel_style(Color(0.025,0.045,0.055,0.72),87))
	joystick.add_child(outer)
	stick=Panel.new()
	stick.size=Vector2(66,66)
	stick.position=Vector2(62,62)
	stick.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stick.add_theme_stylebox_override("panel",panel_style(Color(0.72,0.78,0.82,0.88),33))
	joystick.add_child(stick)
	var movement_label := Label.new()
	movement_label.text="MOVE"
	movement_label.position=Vector2(65,-23)
	movement_label.add_theme_font_size_override("font_size",15)
	joystick.add_child(movement_label)
	var right := VBoxContainer.new()
	input_root.add_child(right)
	right.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	right.offset_left=-240
	right.offset_right=-20
	right.offset_top=-290
	right.offset_bottom=-14
	right.add_theme_constant_override("separation",6)
	action_picker = OptionButton.new()
	action_picker.custom_minimum_size=Vector2(220,49)
	action_picker.add_theme_font_size_override("font_size",18)
	for key in action_names:
		action_picker.add_item(rig.label_for(key))
	action_picker.item_selected.connect(select_action)
	right.add_child(action_picker)
	for item in ["ACTION","BRISK WALK","CAMERA","RESET"]:
		var b := Button.new()
		b.text = item
		b.custom_minimum_size = Vector2(220,49)
		b.add_theme_font_size_override("font_size",18)
		b.pressed.connect(command.bind(item))
		right.add_child(b)
		if item=="ACTION": action_button=b
		if item=="BRISK WALK": walk_button=b
	var hint := Label.new()
	input_root.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_left=240
	hint.offset_right=-245
	hint.offset_top=-38
	hint.offset_bottom=-12
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hint.text="Left stick: move   •   Right side: look   •   E: action   •   Tab: next action"
	hint.add_theme_font_size_override("font_size",14)
	hint.mouse_filter=Control.MOUSE_FILTER_IGNORE

func select_action(i: int) -> void:
	action_index=i
	if action_picker!=null:
		action_picker.select(i)
	if action_button!=null:
		action_button.text="DO: "+rig.label_for(action_names[i]).to_upper()

func command(item: String) -> void:
	match item:
		"ACTION": do_action()
		"BRISK WALK":
			sprint_touch = not sprint_touch
			walk_button.text="BRISK: ON" if sprint_touch else "BRISK WALK"
		"CAMERA": heading += PI
		"RESET":
			clear_input()
			player.position=Vector3(0,0.08,-2)
			player.velocity=Vector3.ZERO
			checkpoint=0
			waypoint.show()
			waypoint.position=checkpoints[0]+Vector3(0,1.5,0)
			waypoint.text="01  /  INSPECT"
			task_label.text="Inspect checkpoint 01"
			interact_time=0.0
			active_action=""
			play_clip("idle",1.0)

func perform_action(key: String) -> bool:
	if not rig.perform(key):
		return false
	active_action=key
	current_clip=rig.clip_for(key)
	interact_time=rig.duration_for(key)
	action_log[key]=true
	print("ACTION_OK ",key," clip=",current_clip)
	return true

func do_action() -> void:
	if player==null:
		return
	if checkpoint<checkpoints.size() and player.position.distance_to(checkpoints[checkpoint])<1.7:
		checkpoint+=1
		if checkpoint==checkpoints.size():
			waypoint.hide()
			task_label.text="PATROL COMPLETE / Explore or reset"
		else:
			waypoint.position=checkpoints[checkpoint]+Vector3(0,1.5,0)
			waypoint.text="%02d  /  INSPECT" % (checkpoint+1)
			task_label.text="Inspect checkpoint %02d" % (checkpoint+1)
	perform_action(action_names[action_index])

func clear_input() -> void:
	touch_dir=Vector2.ZERO
	move_finger=-1
	orbit_finger=-1
	mouse_move=false
	mouse_orbit=false
	if stick!=null:
		stick.position=Vector2(62,62)

func move_rect() -> Rect2:
	return joystick.get_global_rect().grow(25)

func update_joystick(p: Vector2) -> void:
	var center := joystick.get_global_rect().get_center()
	touch_dir=((p-center)/70.0).limit_length()
	if touch_dir.length()<0.09: touch_dir=Vector2.ZERO
	stick.position=Vector2(62,62)+touch_dir*54.0

func camera_drag(relative: Vector2) -> void:
	heading-=relative.x*0.006
	pitch=clampf(pitch+relative.y*0.004,0.05,0.65)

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
	var brisk := sprint_touch or Input.is_physical_key_pressed(KEY_SHIFT) or (not pads.is_empty() and Input.is_joy_button_pressed(pads[0],JOY_BUTTON_LEFT_STICK))
	var speed := BRISK_SPEED if brisk else WALK_SPEED
	var target := wish*speed
	interact_time = maxf(0.0,interact_time-delta)
	if interact_time>0 and d.length()>0.1:
		interact_time = 0.0
		active_action = ""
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
		active_action=""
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
	var moving_now := actual>0.15
	if moving_now and not was_moving: print("LOCOMOTION_START")
	if was_moving and not moving_now: print("LOCOMOTION_STOP")
	was_moving=moving_now

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT or what==NOTIFICATION_APPLICATION_PAUSED:
		clear_input()

func _input(event: InputEvent) -> void:
	if player==null or joystick==null:
		return
	# Assign each touch exactly once on press; movement stays movement until release.
	# No region changes during drag, even if a finger crosses the screen.
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if move_finger<0 and move_rect().has_point(event.position):
				move_finger=event.index
				update_joystick(event.position)
				get_viewport().set_input_as_handled()
			elif orbit_finger<0 and event.position.x>get_viewport().get_visible_rect().size.x*0.48 and event.position.y<get_viewport().get_visible_rect().size.y*0.57:
				orbit_finger=event.index
				get_viewport().set_input_as_handled()
		else:
			if event.index==move_finger:
				move_finger=-1
				touch_dir=Vector2.ZERO
				stick.position=Vector2(62,62)
				get_viewport().set_input_as_handled()
			elif event.index==orbit_finger:
				orbit_finger=-1
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index==move_finger:
			update_joystick(event.position)
			get_viewport().set_input_as_handled()
		elif event.index==orbit_finger:
			camera_drag(event.relative)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device!=-1:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed and move_rect().has_point(event.position):
				mouse_move=true
				update_joystick(event.position)
				get_viewport().set_input_as_handled()
			elif not event.pressed and mouse_move:
				mouse_move=false
				touch_dir=Vector2.ZERO
				stick.position=Vector2(62,62)
				get_viewport().set_input_as_handled()
		elif event.button_index==MOUSE_BUTTON_RIGHT:
			mouse_orbit=event.pressed
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and event.device!=-1:
		if mouse_move:
			update_joystick(event.position)
			get_viewport().set_input_as_handled()
		elif mouse_orbit:
			camera_drag(event.relative)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode==KEY_E:
			do_action()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_TAB:
			select_action((action_index+1)%action_names.size())
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if capture:
		elapsed += delta
		if elapsed>1.7:
			get_viewport().get_texture().get_image().save_png("user://yard.png")
			get_tree().quit()

func smoke_test() -> void:
	await get_tree().physics_frame
	await get_tree().process_frame
	var center := joystick.get_global_rect().get_center()
	var down := InputEventScreenTouch.new()
	down.index=3
	down.pressed=true
	down.position=center+Vector2(0,-60)
	_input(down)
	var start := player.position
	var start_heading := heading
	for i in range(90):
		await get_tree().physics_frame
	var drag := InputEventScreenDrag.new()
	drag.index=3
	drag.position=Vector2(900,320)
	drag.relative=Vector2(800,-250)
	_input(drag)
	if move_finger!=3 or orbit_finger!=-1 or absf(heading-start_heading)>0.001 or touch_dir.length()<0.5:
		push_error("Movement touch switched to camera")
		get_tree().quit(5)
		return
	var look := InputEventScreenTouch.new()
	look.index=7
	look.pressed=true
	look.position=Vector2(850,250)
	_input(look)
	var look_drag := InputEventScreenDrag.new()
	look_drag.index=7
	look_drag.position=Vector2(900,250)
	look_drag.relative=Vector2(50,0)
	_input(look_drag)
	if move_finger!=3 or orbit_finger!=7 or touch_dir.length()<0.5 or absf(heading-start_heading)<0.1:
		push_error("Simultaneous touch ownership failed")
		get_tree().quit(6)
		return
	look.pressed=false
	_input(look)
	if move_finger!=3 or touch_dir.length()<0.5:
		get_tree().quit(7)
		return
	down.pressed=false
	_input(down)
	if touch_dir!=Vector2.ZERO or move_finger!=-1 or player.position.distance_to(start)<0.5:
		push_error("Movement or release failed")
		get_tree().quit(8)
		return
	print("TOUCH_OWNERSHIP_OK")
	for key in action_names:
		if not perform_action(key):
			get_tree().quit(9)
			return
		anim.advance(0.15)
		if not anim.is_playing():
			get_tree().quit(10)
			return
	if action_log.size()<8:
		get_tree().quit(11)
		return
	print("YARD_SMOKE_OK movement, independent multitouch, action library ",action_log.size())
	get_tree().quit(0)
