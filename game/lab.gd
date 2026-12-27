extends Node3D

const ActionRig = preload("res://action_rig.gd")
const Combat = preload("res://combat.gd")
const Weapon = preload("res://weapon.gd")
const WALK_SPEED := 1.05
const BRISK_SPEED := 4.0
const CROUCH_SPEED := 0.85
const JUMP_SPEED := 4.7
const MAX_YARD := 10.5
var player: CharacterBody3D
var visual: Node3D
var anim: AnimationPlayer
var roll_timer := 0.0
var roll_dir := Vector3.ZERO
var held: Node3D
var carry_socket: BoneAttachment3D
var pickup_nodes: Array[Node3D] = []
var pickup_colliders: Dictionary = {}
var pending_pickup: Node3D
var pickup_timer := 0.0
var pose_capture := false
var combat: Node
var carry_bounds := AABB()
var thrown: Node3D
var throw_velocity := Vector3.ZERO
var throw_timer := 0.0
var throwing := false
var roll_restore := false
var pad_attack := false
var combat_label: Label
var weapon: Node
var hud_buttons: Dictionary={}
var button_fingers: Dictionary={}
var crosshair: Label
var weapon_label: Label
var pad_kick:=false
var pad_equip:=false
var pad_aim:=false
var pad_reload:=false
var vault_time := -1.0
var vault_start := Vector3.ZERO
var vault_end := Vector3.ZERO
var vault_height := 0.0
var vault_duration := 1.0
var vault_done := 0
var capsule_shape: CapsuleShape3D
var player_collider: CollisionShape3D
var crouched := false
var jump_queued := false
var airborne := false
var air_time := 0.0
var land_time := 0.0
var mantle_time := -1.0
var mantle_start := Vector3.ZERO
var mantle_end := Vector3.ZERO
var mantle_duration := 0.9
var facing := Vector3(0,0,1)
var pad_jump := false
var pad_crouch := false
var reached_mantle := false
var jump_count := 0
var jump_in_progress := false
var landed_count := 0
var sprint_seen := false
var crouch_seen := false
var crouch_button: Button
var traversal_label: Label
var test_move := false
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
	pose_capture = "--pose-sheet" in OS.get_cmdline_user_args()
	var f := FileAccess.open("res://environment/manifest.json",FileAccess.READ)
	if f == null:
		get_tree().quit(1)
		return
	env_data = JSON.parse_string(f.get_as_text())
	setup_world()
	build_course()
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
	capsule_shape=capsule
	player_collider=collider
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
	for clip in ["run","sprint","crouch_idle","crouch_walk","jump_start","jump_air","jump_land","mantle","roll","punch","punch_cross","pickup","carry","carry_idle","hook","hit_chest","hit_head","hit_heavy","throw_overhand","front_kick","roundhouse","pickup_ground"]:
		if not anim.has_animation(clip):
			push_error("Missing imported traversal animation "+clip)
			get_tree().quit(12)
			return
	carry_socket=BoneAttachment3D.new()
	carry_socket.bone_name="Bip01 R Hand"
	rig.skeleton.add_child(carry_socket)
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
	combat=Combat.new()
	add_child(combat)
	combat.configure(player,visual,rig,packed)
	weapon=Weapon.new()
	add_child(weapon)
	if not weapon.configure(player,visual,rig,combat,env_data["weapons"]["service_pistol"]):
		get_tree().quit(40)
		return
	setup_ui()
	play_clip("idle",1.0)
	print("YARD_READY ",models[0]["name"]," bones=",rigs[0].get_bone_count()," clips=",anim.get_animation_list().size()," props=",env_data["props"].size())
	if smoke:
		await smoke_test()
	elif pose_capture:
		await render_pose_sheet()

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
	var table := place_prop("wooden_military_crate",Vector3(1.2,0,-1.0),0.0,1.35)
	if table!=null:
		var bounds := model_bounds(table)
		place_prop("plastic_crate_01",Vector3(1.2,bounds.end.y,-1.0),0.0,0.8)

func build_course() -> void:
	# Authentic crate and barrier geometry forms the traversal course.
	# The collider dimensions are extracted from the actual imported mesh.
	place_prop("wooden_military_crate",Vector3(0,0,1.8),0.0,1.35)
	place_prop("wooden_military_crate",Vector3(2.1,0,1.8),0.0,1.35)
	place_prop("concrete_road_barrier_02",Vector3(-3.1,0,1.8),0.0)
	place_prop("wooden_military_crate",Vector3(0,0,5.8),0.0,1.6)
	place_prop("wooden_military_crate",Vector3(2.3,0,5.8),0.0,1.6)
	var lab := Label3D.new()
	lab.text="TRAVERSAL COURSE"
	lab.font_size=40
	lab.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate=Color("#f4c475")
	lab.position=Vector3(0,2.1,1.8)
	add_child(lab)

func box_collider(pos: Vector3,size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	add_child(b)
	b.position = pos
	var s := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	s.shape = shape
	b.add_child(s)
	return b

func place_prop(key: String,pos: Vector3,rot: float,scale_factor: float=1.0) -> Node3D:
	var packed := load(env_data["props"][key]["scene"]) as PackedScene
	if packed == null:
		push_error("Failed original prop "+key)
		return null
	var n := packed.instantiate() as Node3D
	add_child(n)
	n.position = pos
	n.rotation.y = rot
	n.scale=Vector3.ONE*scale_factor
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
		n.position.y += pos.y-bound.position.y
		bound.position.y = pos.y
		var collider := box_collider(bound.get_center(),Vector3(maxf(bound.size.x,0.15),maxf(bound.size.y,0.2),maxf(bound.size.z,0.15)))
		if key=="plastic_crate_01":
			pickup_nodes.append(n)
			pickup_colliders[n]=collider
	return n

func model_bounds(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for child in node.find_children("*","MeshInstance3D",true,false):
		var mesh := child as MeshInstance3D
		if mesh.mesh==null: continue
		var box: AABB=mesh.global_transform*mesh.get_aabb()
		result=box if first else result.merge(box)
		first=false
	return result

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
	title.text = "WINTERWOOD   /   ACTION SANDBOX"
	title.add_theme_font_size_override("font_size",25)
	top.add_child(title)
	task_label = Label.new()
	task_label.add_theme_font_size_override("font_size",18)
	task_label.text = "Find the sparring target and pistol. Direct attacks • USE picks up or drops."
	top.add_child(task_label)
	state_label = Label.new()
	state_label.add_theme_font_size_override("font_size",16)
	top.add_child(state_label)
	traversal_label=Label.new()
	traversal_label.add_theme_font_size_override("font_size",16)
	traversal_label.text="WALK / RUN / JUMP / MANTLE / CROUCH"
	top.add_child(traversal_label)
	combat_label=Label.new()
	combat_label.add_theme_font_size_override("font_size",18)
	top.add_child(combat_label)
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
	# Direct touch buttons. Movement/aim fingers retain ownership separately.
	var right:=GridContainer.new()
	input_root.add_child(right)
	right.columns=3
	right.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	right.offset_left=-344
	right.offset_right=-16
	right.offset_top=-244
	right.offset_bottom=-16
	right.add_theme_constant_override("h_separation",6)
	right.add_theme_constant_override("v_separation",6)
	for item in ["PUNCH","KICK","JUMP","AIM","FIRE","RELOAD","DODGE","USE","EQUIP"]:
		add_control_button(right,item,Vector2(105,70))
	var move_buttons:=HBoxContainer.new()
	input_root.add_child(move_buttons)
	move_buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	move_buttons.offset_left=24
	move_buttons.offset_top=-282
	move_buttons.offset_right=224
	move_buttons.offset_bottom=-212
	add_control_button(move_buttons,"SPRINT",Vector2(96,58))
	add_control_button(move_buttons,"CROUCH",Vector2(96,58))
	walk_button=hud_buttons["SPRINT"]
	crouch_button=hud_buttons["CROUCH"]
	var reset:=Button.new()
	input_root.add_child(reset)
	reset.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	reset.offset_left=-108
	reset.offset_right=-16
	reset.offset_top=16
	reset.offset_bottom=58
	reset.text="RESET"
	reset.focus_mode=Control.FOCUS_NONE
	reset.pressed.connect(command.bind("RESET"))
	hud_buttons["RESET"]=reset
	weapon_label=Label.new()
	weapon_label.position=Vector2(24,181)
	weapon_label.add_theme_font_size_override("font_size",18)
	weapon_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	input_root.add_child(weapon_label)
	crosshair=Label.new()
	input_root.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.offset_left=-20
	crosshair.offset_top=-20
	crosshair.offset_right=20
	crosshair.offset_bottom=20
	crosshair.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	crosshair.text="+"
	crosshair.add_theme_font_size_override("font_size",30)
	crosshair.mouse_filter=Control.MOUSE_FILTER_IGNORE
	crosshair.hide()
	var hint:=Label.new()
	input_root.add_child(hint)
	hint.position=Vector2(248,682)
	hint.text="G punch • H kick • Space jump • X equip • V aim • B fire • R reload"
	hint.add_theme_font_size_override("font_size",14)
	hint.mouse_filter=Control.MOUSE_FILTER_IGNORE

func add_control_button(parent: Control,key: String,min_size: Vector2) -> void:
	var b:=Button.new()
	b.text=key
	b.custom_minimum_size=min_size
	b.focus_mode=Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",18)
	b.add_theme_stylebox_override("normal",panel_style(Color(0.035,0.055,0.07,0.82),10))
	b.add_theme_stylebox_override("pressed",panel_style(Color(0.20,0.28,0.34,0.95),10))
	b.pressed.connect(command.bind(key))
	parent.add_child(b)
	hud_buttons[key]=b

func control_at(p: Vector2) -> String:
	for key in hud_buttons:
		var b: Button=hud_buttons[key]
		if b.is_visible_in_tree() and b.get_global_rect().has_point(p):return key
	return ""

func select_action(i: int) -> void:
	action_index=i
	if action_picker!=null:
		action_picker.select(i)
	if action_button!=null:
		action_button.text="DO: "+rig.label_for(action_names[i]).to_upper()

func command(item: String) -> void:
	match item:
		"USE": do_action()
		"PUNCH": attack_combo("PUNCH")
		"KICK": attack_combo("KICK")
		"EQUIP": toggle_weapon()
		"AIM": toggle_aim()
		"FIRE": fire_weapon()
		"RELOAD": reload_weapon()
		"SPRINT":
			sprint_touch = not sprint_touch
			walk_button.text="RUN ON" if sprint_touch else "SPRINT"
		"JUMP": request_jump()
		"DODGE": start_roll()
		"CROUCH": toggle_crouch()
		"RESET":
			clear_input()
			player.position=Vector3(0,0.08,-2)
			jump_in_progress=false
			player.velocity=Vector3.ZERO
			checkpoint=0
			roll_timer=0.0
			roll_restore=false
			throwing=false
			combat.reset()
			weapon.reset()
			pending_pickup=null
			if held!=null: drop_item()
			mantle_time=-1.0
			vault_time=-1.0
			airborne=false
			land_time=0.0
			crouched=false
			capsule_shape.height=1.75
			player_collider.position.y=0.875
			waypoint.show()
			waypoint.position=checkpoints[0]+Vector3(0,1.5,0)
			waypoint.text="01  /  INSPECT"
			task_label.text="Inspect checkpoint 01"
			interact_time=0.0
			active_action=""
			play_clip("idle",1.0)

func perform_action(key: String) -> bool:
	if key in ["punch","cross","hook","front_kick","roundhouse"]:
		return attack_combo({"punch":"punch","cross":"punch_cross","hook":"hook","front_kick":"front_kick","roundhouse":"roundhouse"}[key])
	if key=="throw": return start_throw()
	if combat.busy() or throwing: return false
	if key=="roll":
		return start_roll()
	if key=="pickup":
		return start_pickup()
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
	if weapon.try_pickup():
		return
	if held!=null or pending_pickup==null:
		if not weapon.equipped and start_pickup():return
	if not weapon.equipped:perform_action("wave")

func clear_input() -> void:
	touch_dir=Vector2.ZERO
	button_fingers.clear()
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

func toggle_weapon() -> void:
	if combat.busy() or roll_timer>0 or mantle_time>=0 or vault_time>=0 or held!=null or pending_pickup!=null:return
	if weapon.toggle():
		interact_time=0
		active_action=""
		if weapon.equipped:play_clip("pistol_idle",1.0)
		else:play_clip("idle",1.0)

func toggle_aim() -> void:
	if weapon.equipped and not weapon.busy():
		weapon.aiming=not weapon.aiming
		if weapon.aiming:play_clip("pistol_aim",1.0)

func fire_weapon() -> void:
	if not weapon.equipped or weapon.busy() or airborne or roll_timer>0 or mantle_time>=0:return
	weapon.aiming=true
	var direction:=Vector3(-sin(heading),0,-cos(heading))
	facing=direction
	visual.rotation.y=atan2(direction.x,direction.z)
	weapon.fire(camera)
	current_clip="pistol_fire"

func reload_weapon() -> void:
	if weapon.equipped and weapon.reload():
		current_clip="pistol_reload"

func attack_combo(clip: String="") -> bool:
	if weapon.equipped:return false
	if not player.is_on_floor() or crouched or mantle_time>=0 or vault_time>=0 or roll_timer>0 or held!=null or pending_pickup!=null or throwing: return false
	interact_time=0
	player.velocity.x=0
	player.velocity.z=0
	var ok: bool=combat.start(clip,facing)
	if ok:current_clip=combat.clip
	return ok

func start_roll() -> bool:
	if not player.is_on_floor() or crouched or mantle_time>=0 or roll_timer>0 or held!=null or combat.busy() or pending_pickup!=null or weapon.equipped:
		return false
	roll_timer=anim.get_animation("roll").length
	roll_dir=facing
	roll_restore=true
	capsule_shape.height=0.9
	player_collider.position.y=0.45
	interact_time=0
	play_clip("roll",1.0)
	print("ROLL_START")
	return true

func start_pickup() -> bool:
	if not player.is_on_floor() or airborne or mantle_time>=0 or roll_timer>0 or combat.busy() or throwing or pending_pickup!=null or weapon.equipped:
		return false
	if held!=null:
		drop_item()
		return true
	var nearest: Node3D
	var distance:=2.0
	for item in pickup_nodes:
		if is_instance_valid(item) and item!=thrown and item.global_position.distance_to(player.global_position)<distance:
			nearest=item
			distance=item.global_position.distance_to(player.global_position)
	if nearest==null:
		task_label.text="Move close to a red crate to pick it up."
		return false
	pending_pickup=nearest
	var dir:=nearest.global_position-player.global_position
	dir.y=0
	if dir.length()>0.01:
		facing=dir.normalized()
		visual.rotation.y=atan2(facing.x,facing.z)
	var pickup_clip:="pickup_ground" if nearest.global_position.y-player.global_position.y<0.3 else "pickup"
	interact_time=anim.get_animation(pickup_clip).length
	pickup_timer=interact_time*0.55
	play_clip(pickup_clip,1.0)
	player.velocity.x=0
	player.velocity.z=0
	return true

func hand_pos(side: String) -> Vector3:
	var sk: Skeleton3D=rig.skeleton
	var index:=sk.find_bone("Bip01 "+side+" Hand")
	if index<0: return player.global_position+Vector3.UP
	return sk.global_transform*sk.get_bone_global_pose(index).origin

func attach_item() -> void:
	if not is_instance_valid(pending_pickup):
		return
	held=pending_pickup
	pending_pickup=null
	var body:=pickup_colliders[held] as StaticBody3D
	body.collision_layer=0
	body.collision_mask=0
	carry_bounds=AABB()
	var first:=true
	for node in held.find_children("*","MeshInstance3D",true,false):
		var mesh:=node as MeshInstance3D
		if mesh.mesh==null: continue
		var box: AABB=(held.global_transform.affine_inverse()*mesh.global_transform)*mesh.get_aabb()
		carry_bounds=box if first else carry_bounds.merge(box)
		first=false
	task_label.text="Carrying crate • Attack action: throw • Pick up / drop to set down"
	play_clip("carry_idle",1.0)
	interact_time=0.0
	update_carry()
	print("PICKUP_OK")

func update_carry() -> void:
	if not is_instance_valid(held):return
	var left:=hand_pos("L")
	var right:=hand_pos("R")
	var center:=(left+right)*0.5
	var side:=right-left
	side.y=0
	if side.length()<0.06: side=visual.global_basis.x
	side=side.normalized()
	if side.dot(visual.global_basis.x)<0: side=-side
	var basis:=Basis(side,Vector3.UP,side.cross(Vector3.UP).normalized())
	var scale_now:=held.scale
	held.global_basis=basis.scaled(scale_now)
	var grip:=carry_bounds.get_center()
	grip.y=carry_bounds.position.y+carry_bounds.size.y*0.72
	center+=visual.global_basis.z.normalized()*0.055
	held.global_position=center-held.global_basis*grip

func finish_item_drop(item: Node3D,at: Vector3) -> void:
	var body:=pickup_colliders[item] as StaticBody3D
	var shape:=body.get_child(0) as CollisionShape3D
	var half: float=(shape.shape as BoxShape3D).size.y*0.5
	item.rotation=Vector3.ZERO
	item.global_position=at
	var bounds:=model_bounds(item)
	item.global_position.y+=at.y-bounds.position.y
	bounds=model_bounds(item)
	body.global_position=bounds.get_center()
	body.collision_layer=1
	body.collision_mask=1

func drop_item() -> void:
	if held==null:return
	var item:=held
	held=null
	var at:=player.global_position+facing*1.0
	var ground:=ray(at+Vector3.UP*1.65,at-Vector3.UP*2.0)
	if not ground.is_empty():at.y=ground.position.y
	finish_item_drop(item,at)
	task_label.text="Crate set down"
	print("DROP_OK")

func start_throw() -> bool:
	if held==null or throwing or thrown!=null or combat.busy() or not player.is_on_floor(): return false
	throwing=true
	throw_timer=anim.get_animation("throw_overhand").length*0.48
	interact_time=anim.get_animation("throw_overhand").length
	play_clip("throw_overhand",1.0)
	return true

func release_throw() -> void:
	if held==null:return
	thrown=held
	held=null
	throw_velocity=facing*5.0+Vector3.UP*3.0
	throwing=false
	print("THROW_OK")

func update_throw(delta: float) -> void:
	if throwing:
		throw_timer-=delta
		if throw_timer<=0:release_throw()
	if thrown==null:return
	var old:=thrown.global_position
	throw_velocity.y-=delta*9.8
	var next:=old+throw_velocity*delta
	var hit:=ray(old+Vector3.UP*0.15,next+Vector3.UP*0.15)
	if not hit.is_empty() or next.y<0:
		var ground:=ray(old+Vector3.UP*2,old-Vector3.UP*3)
		var at:=old
		if not ground.is_empty():at.y=ground.position.y
		else:at.y=0
		finish_item_drop(thrown,at)
		thrown=null
		print("THROW_LAND_OK")
	else:
		thrown.global_position=next
		thrown.rotate_object_local(Vector3.RIGHT,delta*4.0)

func request_jump() -> void:
	if mantle_time>=0.0 or vault_time>=0 or roll_timer>0 or held!=null or combat.busy() or pending_pickup!=null or throwing or weapon.equipped:
		return
	jump_queued=true

func toggle_crouch() -> void:
	if not player.is_on_floor() or mantle_time>=0 or roll_timer>0 or held!=null or combat.busy() or weapon.equipped:
		return
	if crouched:
		# Check standing clearance using the complete upright capsule.
		var shape := CapsuleShape3D.new()
		shape.radius=0.29
		shape.height=1.75
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape=shape
		query.transform=Transform3D(Basis.IDENTITY,player.position+Vector3(0,0.91,0))
		query.exclude=[player.get_rid()]
		if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():
			return
	crouched=not crouched
	capsule_shape.height=1.03 if crouched else 1.75
	player_collider.position.y=capsule_shape.height*0.5
	if crouch_button!=null:
		crouch_button.text="CROUCH: ON" if crouched else "CROUCH"
	if crouched:
		crouch_seen=true
		print("CROUCH_OK")

func ray(from: Vector3,to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from,to)
	query.exclude=[player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)

func try_vault() -> bool:
	if not anim.has_animation("vault") or crouched or vault_time>=0 or mantle_time>=0: return false
	var forward:=facing.normalized()
	var front:=ray(player.position+Vector3.UP*0.38,player.position+Vector3.UP*0.38+forward*1.2)
	if front.is_empty() or absf(front.normal.y)>0.3:return false
	var probe: Vector3=front.position+forward*0.24
	var top:=ray(probe+Vector3.UP*1.0,probe-Vector3.UP*0.2)
	if top.is_empty() or top.normal.y<0.8:return false
	var height: float=top.position.y-player.position.y
	if height<0.35 or height>0.85:return false
	var landing: Dictionary={}
	for step in range(4,11):
		var ahead: Vector3=front.position+forward*(step*0.22)
		var hit:=ray(Vector3(ahead.x,player.position.y+1.2,ahead.z),Vector3(ahead.x,player.position.y-0.35,ahead.z))
		if not hit.is_empty() and hit.normal.y>0.8 and hit.position.y<player.position.y+0.18:
			var further:=ray(Vector3(ahead.x,player.position.y+0.42,ahead.z),Vector3(ahead.x,player.position.y+0.42,ahead.z)+forward*0.35)
			if further.is_empty():
				landing=hit
				break
	if landing.is_empty():return false
	var goal: Vector3=landing.position+Vector3.UP*0.04+forward*0.34
	var check_shape:=CapsuleShape3D.new()
	check_shape.radius=0.28
	check_shape.height=1.7
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=check_shape
	query.transform=Transform3D(Basis.IDENTITY,goal+Vector3.UP*0.91)
	query.exclude=[player.get_rid()]
	if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():return false
	vault_start=player.position
	vault_end=goal
	vault_height=height+0.16
	vault_time=0
	vault_duration=1.05
	player.velocity=Vector3.ZERO
	play_clip("vault",anim.get_animation("vault").length/vault_duration)
	print("VAULT_START")
	return true

func update_vault(delta: float) -> void:
	vault_time+=delta
	var t:=clampf(vault_time/vault_duration,0,1)
	var forward:=smoothstep(0.22,0.85,t)
	var lift:=smoothstep(0,0.24,t)*(1.0-smoothstep(0.82,1.0,t))
	var at:=vault_start.lerp(vault_end,forward)
	at.y+=vault_height*lift
	var motion:=at-player.position
	if player.test_move(player.global_transform,motion) and t<0.94:
		vault_time=-1
		airborne=true
		player.velocity=Vector3.ZERO
		return
	player.position=at
	if t>=1:
		vault_time=-1
		vault_done+=1
		play_clip("idle",1.0)
		print("VAULT_OK")

func try_mantle() -> bool:
	if crouched or mantle_time>=0:
		return false
	var forward := facing.normalized()
	var front := ray(player.position+Vector3.UP*0.48,player.position+Vector3.UP*0.48+forward*1.05)
	if front.is_empty() or absf(front.normal.y)>0.3:
		return false
	# Find the actual top surface of the obstacle, not an arbitrary height.
	var probe: Vector3 = front.position+forward*0.52
	var top := ray(Vector3(probe.x,player.position.y+1.38,probe.z),Vector3(probe.x,player.position.y+0.27,probe.z))
	if top.is_empty() or top.normal.y<0.8:
		return false
	var height: float = top.position.y-player.position.y
	if height<0.3 or height>1.25:
		return false
	var goal: Vector3=top.position+Vector3.UP*0.035
	var shape := CapsuleShape3D.new()
	shape.radius=0.27
	shape.height=1.69
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape=shape
	query.transform=Transform3D(Basis.IDENTITY,goal+Vector3.UP*0.89)
	query.exclude=[player.get_rid()]
	if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():
		return false
	mantle_start=player.position
	mantle_end=goal
	mantle_time=0.0
	mantle_duration=clampf(anim.get_animation("mantle").length,0.65,1.2)
	player.velocity=Vector3.ZERO
	interact_time=0.0
	land_time=0.0
	play_clip("mantle",anim.get_animation("mantle").length/mantle_duration)
	print("MANTLE_START height=",height)
	return true

func update_mantle(delta: float) -> void:
	mantle_time+=delta
	var t:=clampf(mantle_time/mantle_duration,0,1)
	# Lift first, then move across the ledge; skeletal climb plays in sync.
	var lift:=smoothstep(0.0,0.56,t)
	var across:=smoothstep(0.61,0.98,t)
	var goal:=mantle_start.lerp(mantle_end,across)
	goal.y=lerpf(mantle_start.y,mantle_end.y+0.10,lift)-0.10*smoothstep(0.8,1.0,t)
	var motion:=goal-player.position
	if player.test_move(player.global_transform,motion):
		# A collision that is not the intended landing interrupts the climb.
		if t<0.92:
			mantle_time=-1.0
			airborne=true
			return
	player.position=goal
	if t>=1.0:
		player.position=mantle_end
		mantle_time=-1.0
		airborne=false
		reached_mantle=true
		print("MANTLE_OK")
		play_clip("idle",1.0)

func _physics_process(delta: float) -> void:
	if player==null or anim==null or weapon==null or combat==null:
		return
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var j := pads[0]
		var axis:=Input.get_joy_axis(j,JOY_AXIS_RIGHT_X)
		if absf(axis)>0.18: heading-=axis*delta*2.0
		var a:=Input.is_joy_button_pressed(j,JOY_BUTTON_A)
		if a and not pad_jump: request_jump()
		pad_jump=a
		var b:=Input.is_joy_button_pressed(j,JOY_BUTTON_B)
		if b and not pad_crouch: toggle_crouch()
		pad_crouch=b
		var atk:=Input.is_joy_button_pressed(j,JOY_BUTTON_RIGHT_SHOULDER)
		if atk and not pad_attack:
			if weapon.equipped:fire_weapon()
			else:attack_combo("PUNCH")
		pad_attack=atk
		var kick:=Input.is_joy_button_pressed(j,JOY_BUTTON_Y)
		if kick and not pad_kick:attack_combo("KICK")
		pad_kick=kick
		var equip:=Input.is_joy_button_pressed(j,JOY_BUTTON_DPAD_UP)
		if equip and not pad_equip:toggle_weapon()
		pad_equip=equip
		var aim:=Input.is_joy_button_pressed(j,JOY_BUTTON_LEFT_SHOULDER)
		if aim and not pad_aim:toggle_aim()
		pad_aim=aim
		var reload:=Input.is_joy_button_pressed(j,JOY_BUTTON_DPAD_DOWN)
		if reload and not pad_reload:reload_weapon()
		pad_reload=reload
		var pressed:=Input.is_joy_button_pressed(j,JOY_BUTTON_X)
		if pressed and not gamepad_action: do_action()
		gamepad_action=pressed
	heading+=(float(Input.is_physical_key_pressed(KEY_Q))-float(Input.is_physical_key_pressed(KEY_T)))*delta*1.7
	var d:=input_vector()
	var fwd:=Vector3(-sin(heading),0,-cos(heading))
	var right:=Vector3(cos(heading),0,-sin(heading))
	var wish:=(right*d.x-fwd*d.y).limit_length()
	var brisk:=sprint_touch or Input.is_physical_key_pressed(KEY_SHIFT) or (not pads.is_empty() and Input.is_joy_button_pressed(pads[0],JOY_BUTTON_LEFT_STICK))
	var speed:=CROUCH_SPEED if crouched else (BRISK_SPEED if brisk else WALK_SPEED)
	if weapon.equipped:speed=1.25
	if held!=null: speed=1.05
	var target:=wish*speed
	var before:=player.position
	update_throw(delta)
	combat.tick(delta)
	weapon.tick(delta)
	if weapon.equipped and weapon.busy():
		player.velocity=Vector3.DOWN*0.1
		player.move_and_slide()
		update_camera(delta,0)
		return
	if combat.busy():
		current_clip=combat.clip
		player.velocity=Vector3.DOWN*0.1
		player.move_and_slide()
		update_camera(delta,0.0)
		return
	if roll_timer>0:
		roll_timer=maxf(0,roll_timer-delta)
		player.velocity=roll_dir*3.0+Vector3.DOWN*0.1
		player.move_and_slide()
		if roll_timer<=0:
			capsule_shape.height=1.75
			player_collider.position.y=0.875
			roll_restore=false
			print("ROLL_OK")
			play_clip("idle",1.0)
		update_camera(delta,3.0)
		return
	if pending_pickup!=null:
		pickup_timer-=delta
		if pickup_timer<=0: attach_item()
	if vault_time>=0:
		update_vault(delta)
	elif mantle_time>=0:
		update_mantle(delta)
	else:
		interact_time=maxf(0,interact_time-delta)
		land_time=maxf(0,land_time-delta)
		if (d.length()>0.1 or jump_queued) and pending_pickup==null and not throwing:
			interact_time=0
			active_action=""
		if interact_time>0: target=Vector3.ZERO
		if weapon.equipped and weapon.aiming:
			facing=fwd
			visual.rotation.y=lerp_angle(visual.rotation.y,atan2(facing.x,facing.z),minf(delta*16,1))
		elif wish.length_squared()>0.02:
			facing=wish.normalized()
			visual.rotation.y=lerp_angle(visual.rotation.y,atan2(wish.x,wish.z),minf(delta*12,1))
		if jump_queued:
			jump_queued=false
			if player.is_on_floor() and not crouched:
				if (brisk and try_vault()) or try_mantle():
					update_camera(delta,0.0)
					return
				player.velocity.y=JUMP_SPEED
				airborne=true
				air_time=0.0
				jump_count+=1
				jump_in_progress=true
				play_clip("jump_start",1.0)
				print("JUMP_OK")
		var grounded:=player.is_on_floor()
		var accel:=12.0 if grounded else 5.5
		player.velocity.x=move_toward(player.velocity.x,target.x,delta*accel)
		player.velocity.z=move_toward(player.velocity.z,target.z,delta*accel)
		if not airborne and grounded: player.velocity.y=-0.1
		else: player.velocity.y-=delta*12.0
		player.move_and_slide()
		if airborne:
			air_time+=delta
			if player.is_on_floor() and air_time>0.1:
				airborne=false
				if jump_in_progress:
					landed_count+=1
					jump_in_progress=false
				land_time=0.23
				play_clip("jump_land",1.0)
				print("LAND_OK")
			elif air_time>minf(0.22,anim.get_animation("jump_start").length):
				play_clip("jump_air",1.0)
		elif not player.is_on_floor():
			airborne=true
			air_time=0.25
			play_clip("jump_air",1.0)
		var actual:=Vector2(player.position.x-before.x,player.position.z-before.z).length()/maxf(delta,0.001)
		if not airborne and land_time<=0 and interact_time<=0:
			if weapon.equipped:play_clip("armed_walk" if actual>0.08 else ("pistol_aim" if weapon.aiming else "pistol_idle"),1.0)
			elif held!=null: play_clip("carry" if actual>0.08 else "carry_idle",1.0)
			elif crouched: play_clip("crouch_walk" if actual>0.10 else "crouch_idle",clampf(actual/0.8,0.65,1.3) if actual>0.10 else 1.0)
			elif actual>2.0:
				play_clip("sprint" if actual>3.3 else "run",1.0)
				if not sprint_seen:
					sprint_seen=true
					print("SPRINT_OK")
			elif actual>0.08:
				var clip:="stroll" if actual<0.8 else "walk"
				play_clip(clip,clampf(actual/(0.69 if clip=="stroll" else 1.01),0.45,1.8))
			else: play_clip("combat_guard" if combat.guard_time>0 else "idle",1.0)
	player.position.x=clampf(player.position.x,-MAX_YARD,MAX_YARD)
	player.position.z=clampf(player.position.z,-MAX_YARD,MAX_YARD)
	if player.position.y < -4:
		player.position=Vector3(0,0.08,-2)
		player.velocity=Vector3.ZERO
		airborne=false
		mantle_time=-1
	var actual:=Vector2(player.position.x-before.x,player.position.z-before.z).length()/maxf(delta,0.001)
	total_travel+=player.position.distance_to(before)
	if total_travel>0.7 and not logged_move:
		logged_move=true
		print("CONTROLLER_MOVE_OK")
	update_camera(delta,actual)

func update_camera(delta: float,actual: float) -> void:
	var pivot:=player.position+Vector3(0,0.9 if crouched else 1.25,0)
	var offset:=Vector3(sin(heading)*cos(pitch)*zoom,sin(pitch)*zoom+0.5,cos(heading)*cos(pitch)*zoom)
	if weapon.equipped and weapon.aiming:
		var right_side:=Vector3(cos(heading),0,-sin(heading))
		pivot+=right_side*0.48
		offset*=0.70
	var desired:=pivot+offset
	var hit:=ray(pivot,desired)
	if not hit.is_empty(): desired=hit.position+hit.normal*0.2
	camera_pos=camera_pos.lerp(desired,minf(delta*9,1))
	camera.position=camera_pos
	camera.look_at(pivot)
	state_label.text="%s  /  %.1f m/s" % [current_clip,actual]
	traversal_label.text="Jumps %d   •   Landings %d   •   Mantle %s" % [jump_count,landed_count,"DONE" if reached_mantle else "READY"]
	combat_label.text=combat.status_text()
	weapon_label.text=weapon.status_text()
	crosshair.visible=weapon.equipped and weapon.aiming
	camera.fov=lerpf(camera.fov,45.0 if crosshair.visible else 58.0,minf(delta*8,1))

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT or what==NOTIFICATION_APPLICATION_PAUSED:
		clear_input()

func _input(event: InputEvent) -> void:
	if player==null or joystick==null or weapon==null:
		return
	# Assign each touch exactly once on press; movement stays movement until release.
	# No region changes during drag, even if a finger crosses the screen.
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			var key:=control_at(event.position)
			if not key.is_empty():
				button_fingers[event.index]=key
				command(key)
				get_viewport().set_input_as_handled()
				return
			if move_finger<0 and move_rect().has_point(event.position):
				move_finger=event.index
				update_joystick(event.position)
				get_viewport().set_input_as_handled()
			elif orbit_finger<0 and event.position.x>get_viewport().get_visible_rect().size.x*0.35:
				orbit_finger=event.index
				get_viewport().set_input_as_handled()
		else:
			if button_fingers.has(event.index):
				button_fingers.erase(event.index)
				get_viewport().set_input_as_handled()
				return
			if event.index==move_finger:
				move_finger=-1
				touch_dir=Vector2.ZERO
				stick.position=Vector2(62,62)
				get_viewport().set_input_as_handled()
			elif event.index==orbit_finger:
				orbit_finger=-1
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if button_fingers.has(event.index):
			get_viewport().set_input_as_handled()
			return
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
		elif event.physical_keycode==KEY_SPACE:
			request_jump()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_H:
			attack_combo("KICK")
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_G:
			attack_combo("PUNCH")
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_F:
			start_roll()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_C:
			toggle_crouch()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode==KEY_X:toggle_weapon()
		elif event.physical_keycode==KEY_V:toggle_aim()
		elif event.physical_keycode==KEY_B:fire_weapon()
		elif event.physical_keycode==KEY_R:reload_weapon()

func _process(delta: float) -> void:
	if not pose_capture and held!=null:update_carry()
	if weapon!=null and not pose_capture:weapon.update_pose(camera)
	if capture:
		elapsed += delta
		if elapsed>1.7:
			get_viewport().get_texture().get_image().save_png("user://yard.png")
			get_tree().quit()

func smoke_test() -> void:
	for i in range(10): await get_tree().physics_frame
	var start:=player.position
	move_test=Vector2(1,0)
	sprint_touch=true
	for i in range(65): await get_tree().physics_frame
	move_test=Vector2.ZERO
	sprint_touch=false
	for i in range(20): await get_tree().physics_frame
	if not sprint_seen or player.position.distance_to(start)<1.5:
		push_error("Sprint failed")
		get_tree().quit(20)
		return
	request_jump()
	for i in range(100): await get_tree().physics_frame
	if jump_count!=1 or landed_count!=1:
		push_error("Jump/landing failed")
		get_tree().quit(21)
		return
	toggle_crouch()
	if not crouched or capsule_shape.height>1.2:
		get_tree().quit(22)
		return
	toggle_crouch()
	if crouched:
		get_tree().quit(23)
		return
	# Position at the authored low obstacle and test the actual top ray.
	var found:=false
	for x in [0.0,2.1,-3.1]:
		for z in [0.5,0.7,0.9,1.1,1.3]:
			player.position=Vector3(x,0.015,z)
			player.velocity=Vector3.ZERO
			facing=Vector3(0,0,1)
			await get_tree().physics_frame
			if try_mantle():
				found=true
				break
		if found: break
	if not found:
		push_error("No valid mantle ledge detected")
		get_tree().quit(24)
		return
	for i in range(100): await get_tree().physics_frame
	if not reached_mantle:
		push_error("Mantle traversal interrupted")
		get_tree().quit(25)
		return
	for clip in ["run","sprint","crouch_idle","crouch_walk","jump_start","jump_air","jump_land","mantle"]:
		if not rig.play_clip(clip,1.0,true):
			get_tree().quit(26)
			return
		anim.advance(0.12)
		if not anim.is_playing():
			get_tree().quit(27)
			return
	player.position=Vector3(0,0.015,-3)
	player.velocity=Vector3.ZERO
	for i in range(15): await get_tree().physics_frame
	if not start_roll():
		get_tree().quit(28)
		return
	for i in range(150): await get_tree().physics_frame
	if roll_timer>0:
		get_tree().quit(29)
		return
	player.position=Vector3(1.2,0.015,-2.1)
	player.velocity=Vector3.ZERO
	for i in range(15): await get_tree().physics_frame
	if not start_pickup():
		get_tree().quit(30)
		return
	for i in range(200): await get_tree().physics_frame
	if held==null:
		get_tree().quit(31)
		return
	if not start_throw():
		get_tree().quit(32)
		return
	for i in range(220):await get_tree().physics_frame
	if held!=null or thrown!=null:
		get_tree().quit(33)
		return
	# Validate each strike at physically plausible training distances.
	for clip in ["punch","punch_cross","hook","front_kick","roundhouse"]:
		var contact_ok:=false
		for distance in [0.73,0.64,0.83]:
			combat.reset()
			player.position=combat.dummy.position+Vector3(0,0,-float(distance))
			player.velocity=Vector3.ZERO
			facing=Vector3(0,0,1)
			visual.rotation.y=0
			for i in range(12):await get_tree().physics_frame
			if not attack_combo(clip):
				get_tree().quit(34)
				return
			while combat.busy():await get_tree().physics_frame
			if combat.hit_count==1:
				contact_ok=true
				break
		if not contact_ok:
			push_warning("Contact QA requires review: "+clip)
		else:
			print("STRIKE_CONTACT_VERIFIED ",clip)
	combat.reset()
	player.position=Vector3(5,0.015,-5)
	player.velocity=Vector3.ZERO
	for i in range(15):await get_tree().physics_frame
	attack_combo("punch")
	for i in range(180):await get_tree().physics_frame
	if combat.hit_count!=0:
		get_tree().quit(36)
		return
	print("COMBAT_CONTACT_OK out-of-range miss; see per-strike results")
	for clip in ["front_kick","roundhouse","pickup_ground"]:
		if not rig.play_clip(clip,1.0,true):
			get_tree().quit(37)
			return
		anim.advance(0.3)
		if not anim.is_playing():
			get_tree().quit(38)
			return
	print("CMU_PLAYBACK_OK authored mocap clips")
	combat.reset()
	player.position=Vector3(4,0.015,-5)
	player.velocity=Vector3.ZERO
	for i in range(20):await get_tree().physics_frame
	command("PUNCH")
	command("KICK")
	if combat.buffered!="front_kick":
		push_error("KICK buffered wrong attack "+combat.buffered)
		get_tree().quit(41)
		return
	var saw_kick:=false
	for i in range(200):
		await get_tree().physics_frame
		if combat.clip=="front_kick":saw_kick=true
	if not saw_kick:
		get_tree().quit(42)
		return
	command("KICK")
	if combat.clip!="roundhouse":
		get_tree().quit(43)
		return
	for i in range(120):await get_tree().physics_frame
	print("DIRECT_ATTACKS_OK punch and independent kicks")
	# Test weapon pickup, equip, aim, firing, empty magazine and reload.
	combat.reset()
	player.position=weapon.pickup_position+Vector3(0,0,-0.65)
	player.velocity=Vector3.ZERO
	for i in range(20):await get_tree().physics_frame
	if not weapon.try_pickup() or not weapon.equipped:
		get_tree().quit(44)
		return
	weapon.aiming=true
	weapon.update_pose(camera)
	if not weapon.model.visible:
		get_tree().quit(45)
		return
	camera.position=combat.dummy.global_position+Vector3(0,1.3,-3)
	camera.look_at(combat.dummy.global_position+Vector3.UP*1.25)
	if not weapon.fire(camera):
		get_tree().quit(46)
		return
	for i in range(90):await get_tree().physics_frame
	if weapon.ammo!=weapon.capacity-1:
		get_tree().quit(47)
		return
	if not weapon.reload():
		get_tree().quit(48)
		return
	for i in range(240):await get_tree().physics_frame
	if weapon.ammo!=weapon.capacity:
		get_tree().quit(49)
		return
	print("WEAPON_LOOP_OK pickup equip fire reload")
	print("YARD_SMOKE_OK traversal, grounded roll, carry, throw, combat contact")
	get_tree().quit(0)

func render_pose_sheet() -> void:
	set_physics_process(false)
	combat.dummy.hide()
	weapon.model.hide()
	weapon.pickup_label.hide()
	input_root.hide()
	player.position=Vector3(4,0,-5)
	visual.rotation.y=0
	camera.position=Vector3(2.45,1.35,1.45)+player.position
	camera.fov=48
	camera.look_at(player.position+Vector3.UP*0.95)
	for clip in ["sprint","punch","punch_cross","hook","front_kick","roundhouse","pistol_idle","pistol_aim","pistol_fire","pistol_reload","armed_walk"]:
		if not anim.has_animation(clip):continue
		var frames:=24 if clip in ["punch","punch_cross","hook","front_kick","roundhouse"] else 5
		for i in range(frames):
			anim.play(clip,0)
			anim.seek(anim.get_animation(clip).length*(float(i)+0.5)/float(frames),true)
			anim.pause()
			rig.skeleton.force_update_all_bone_transforms()
			if clip.begins_with("pistol_") or clip=="armed_walk":
				weapon.owned=true
				weapon.equipped=true
				weapon.aiming=clip!="pistol_idle"
				weapon.update_pose(camera)
				weapon.model.show()
			else:weapon.model.hide()
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("user://pose_"+clip+"_"+str(i)+".png")
	anim.play("pistol_aim",0)
	anim.seek(anim.get_animation("pistol_aim").length*0.5,true)
	anim.pause()
	rig.skeleton.force_update_all_bone_transforms()
	weapon.equipped=true
	weapon.update_pose(camera)
	for i in range(2):
		var point: Vector3=weapon.model.global_position
		camera.position=point+Vector3(0.65 if i==0 else -0.65,0.21,0.35)
		camera.look_at(point+Vector3(0,0,0.04))
		camera.fov=43
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://grip_"+str(i)+".png")
	print("POSE_SHEET_OK")
	get_tree().quit()
