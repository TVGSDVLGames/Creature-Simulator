extends Node

var player: CharacterBody3D
var visual: Node3D
var rig: Node
var combat: Node
var model: Node3D
var imported: Node3D
var pickup_position:=Vector3(-1.8,0.0,-0.8)
var owned:=false
var equipped:=false
var aiming:=false
var capacity:=8
var ammo:=8
var reserve:=32
var timer:=0.0
var reloading:=false
var state:=""
var pickup_label: Label3D
var flash: OmniLight3D
var flash_time:=0.0
var grip:=Vector3.ZERO
var base_basis:=Basis.IDENTITY
var mesh_count:=0

func configure(p: CharacterBody3D,v: Node3D,r: Node,c: Node,entry: Dictionary) -> bool:
	player=p
	visual=v
	rig=r
	combat=c
	for clip in ["pistol_idle","pistol_aim","pistol_fire","pistol_reload","armed_walk"]:
		if not rig.player.has_animation(clip):
			push_error("Missing authored weapon animation "+clip)
			return false
	var pack:=load(entry["scene"]) as PackedScene
	if pack==null:return false
	model=Node3D.new()
	model.name="ServicePistol"
	get_parent().add_child(model)
	imported=pack.instantiate() as Node3D
	model.add_child(imported)
	# Preserve original model/materials, hide only disconnected display accessories.
	var meshes: Array[MeshInstance3D]=[]
	for node in imported.find_children("*","MeshInstance3D",true,false):
		var m:=node as MeshInstance3D
		if m.mesh!=null:meshes.append(m)
	if meshes.is_empty():return false
	var main: MeshInstance3D=meshes[0]
	var largest:=0.0
	for m in meshes:
		var b: AABB=m.global_transform*m.get_aabb()
		var measure:=b.size.length()
		if measure>largest:
			largest=measure
			main=m
	var anchor: AABB=main.global_transform*main.get_aabb()
	var bounds:=anchor
	for m in meshes:
		var b: AABB=m.global_transform*m.get_aabb()
		var lname:=str(m.name).to_lower()
		if m!=main and (b.get_center().distance_to(anchor.get_center())>largest*0.85 or lname.contains("bullet") or lname.contains("cartridge")):
			m.hide()
			continue
		bounds=bounds.merge(b)
		mesh_count+=1
	# Convert the supplied asset's longest horizontal axis to our game forward.
	var xlong:=bounds.size.x>bounds.size.z
	var yaw:=PI/2.0 if xlong else 0.0
	var length:=maxf(bounds.size.x,bounds.size.z)
	if length<0.00001:return false
	var scale_factor:=0.24/length
	base_basis=Basis(Vector3.UP,yaw).scaled(Vector3.ONE*scale_factor)
	imported.basis=base_basis
	var b2: AABB=Transform3D(base_basis,Vector3.ZERO)*bounds
	# Place its rear lower grip near the palm; model remains the source mesh.
	grip=Vector3(b2.get_center().x,b2.position.y+b2.size.y*0.34,b2.position.z+b2.size.z*0.27)
	imported.position=-grip
	pickup_label=Label3D.new()
	pickup_label.text="PISTOL • USE"
	pickup_label.font_size=30
	pickup_label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	pickup_label.modulate=Color("#ffe0a8")
	get_parent().add_child(pickup_label)
	pickup_label.position=pickup_position+Vector3.UP*0.75
	flash=OmniLight3D.new()
	flash.light_color=Color("#ffcb7f")
	flash.light_energy=3.5
	flash.omni_range=1.8
	model.add_child(flash)
	flash.position=Vector3(0,0.08,0.17)
	flash.hide()
	set_ground()
	print("WEAPON_MESH_OK ",mesh_count," original mesh parts")
	return true

func set_ground() -> void:
	model.visible=true
	model.basis=Basis(Vector3.FORWARD,PI/2)
	model.position=pickup_position+Vector3.UP*0.10
	pickup_label.show()

func try_pickup() -> bool:
	if owned or player.global_position.distance_to(pickup_position)>1.8:return false
	owned=true
	equipped=true
	aiming=false
	pickup_label.hide()
	rig.play_clip("pistol_idle",1.0,true)
	print("WEAPON_PICKUP_OK")
	return true

func toggle() -> bool:
	if busy():return false
	if not owned:
		return try_pickup()
	equipped=not equipped
	aiming=false
	model.visible=equipped
	return true

func busy() -> bool:
	return timer>0.0

func fire(cam: Camera3D) -> bool:
	if not equipped or busy():return false
	if ammo<=0:
		state="EMPTY • RELOAD"
		return false
	ammo-=1
	rig.play_clip("pistol_fire",1.0,true)
	timer=maxf(0.22,rig.player.get_animation("pistol_fire").length)
	flash_time=0.065
	flash.show()
	state="FIRED"
	# Game-only raycast from the camera reticle to the training target.
	var origin:=cam.global_position
	var direction: Vector3=-cam.global_basis.z
	var query:=PhysicsRayQueryParameters3D.create(origin,origin+direction*35)
	query.exclude=[player.get_rid()]
	var hit:=player.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.collider==combat.dummy_body:
		combat.projectile_hit()
		state="TARGET HIT"
	print("WEAPON_FIRE_OK ammo=",ammo)
	return true

func reload() -> bool:
	if not equipped or busy() or ammo>=capacity or reserve<=0:return false
	reloading=true
	rig.play_clip("pistol_reload",1.0,true)
	timer=rig.player.get_animation("pistol_reload").length
	state="RELOADING"
	return true

func tick(delta: float) -> void:
	flash_time=maxf(0,flash_time-delta)
	flash.visible=flash_time>0
	if timer<=0:return
	timer=maxf(0,timer-delta)
	if timer<=0:
		if reloading:
			var n:=mini(capacity-ammo,reserve)
			ammo+=n
			reserve-=n
			reloading=false
			state="READY"
			print("WEAPON_RELOAD_OK")
		rig.play_clip("pistol_aim" if aiming else "pistol_idle",1.0,true)

func update_pose(cam: Camera3D) -> void:
	if not equipped:return
	var sk: Skeleton3D=rig.skeleton
	var hand:=sk.find_bone("Bip01 R Hand")
	var elbow:=sk.find_bone("Bip01 R Forearm")
	if hand<0 or elbow<0:return
	var h: Vector3=sk.global_transform*sk.get_bone_global_pose(hand).origin
	var e: Vector3=sk.global_transform*sk.get_bone_global_pose(elbow).origin
	var direction: Vector3=visual.global_basis.z.normalized()
	if aiming and not reloading:
		direction=-cam.global_basis.z.normalized()
	else:
		var along:=(h-e).normalized()
		if along.length()>0.5:direction=along
	var up:=Vector3.UP
	if absf(direction.dot(up))>0.94:up=visual.global_basis.x.normalized()
	model.global_basis=Basis.looking_at(direction,up,true)
	model.global_position=h+direction*0.045
	model.show()

func status_text() -> String:
	if not owned:return "UNARMED • Find the pistol"
	if not equipped:return "HOLSTERED • EQUIP"
	return "PISTOL  "+str(ammo)+" / "+str(reserve)+"  •  "+("AIM" if aiming else "LOW READY")+"  "+state

func reset() -> void:
	owned=false
	equipped=false
	aiming=false
	ammo=capacity
	reserve=32
	timer=0
	reloading=false
	state=""
	flash_time=0
	set_ground()
