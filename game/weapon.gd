extends Node

# Fictional game equipment state. All artwork and animation clips are imported.
var stage: Node3D
var player: CharacterBody3D
var visual: Node3D
var rig: Node
var combat: Node
var model: Node3D
var mesh_root: Node3D
var equipped:=false
var aiming:=false
var acquired:=false
var ammo:=8
var reserve:=32
var reloading:=false
var timer:=0.0
var fire_count:=0
var reload_count:=0
var anchor:=Vector3.ZERO
var correction:=Basis.IDENTITY
var model_scale:=1.0
var flash: OmniLight3D
var flash_time:=0.0

func configure(s: Node3D,p: CharacterBody3D,v: Node3D,r: Node,c: Node,resource_path: String) -> bool:
	stage=s
	player=p
	visual=v
	rig=r
	combat=c
	var packed:=load(resource_path) as PackedScene
	if packed==null:return false
	model=Node3D.new()
	stage.add_child(model)
	mesh_root=packed.instantiate() as Node3D
	model.add_child(mesh_root)
	var meshes:=mesh_root.find_children("*","MeshInstance3D",true,false)
	var entries: Array[Dictionary]=[]
	var biggest:=0.0
	var main_box:=AABB()
	for n in meshes:
		var m:=n as MeshInstance3D
		if m.mesh==null:continue
		var box: AABB=(model.global_transform.affine_inverse()*m.global_transform)*m.get_aabb()
		var size:=box.size.length()
		var lname:=str(m.name).to_lower()
		print("WEAPON_MESH ",m.name," ",box)
		entries.append({"mesh":m,"box":box})
		if size>biggest and not ("bullet" in lname or "cartridge" in lname):
			biggest=size
			main_box=box
	if biggest<0.01:return false
	var bounds:=main_box
	for entry in entries:
		var m: MeshInstance3D=entry["mesh"]
		var b: AABB=entry["box"]
		var lname:=str(m.name).to_lower()
		if "bullet" in lname or "cartridge" in lname or not main_box.grow(biggest*0.10).has_point(b.get_center()):
			m.hide()
		else:bounds=bounds.merge(b)
	# Orient the authored model based on its local horizontal long axis and grip-side mesh distribution.
	var axis:=Vector3.RIGHT if bounds.size.x>bounds.size.z else Vector3.BACK
	var long_size:=maxf(bounds.size.x,bounds.size.z)
	var bottom_sum:=0.0
	var count:=0
	for entry in entries:
		var m: MeshInstance3D=entry["mesh"]
		if not m.visible:continue
		var xform:=model.global_transform.affine_inverse()*m.global_transform
		for surface in m.mesh.get_surface_count():
			var arrays:=m.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			for vert in vertices:
				var pos: Vector3=xform*vert
				if pos.y<bounds.position.y+bounds.size.y*0.35:
					bottom_sum+=(pos-bounds.get_center()).dot(axis)
					count+=1
	var grip_side:=bottom_sum/maxf(count,1)
	if grip_side>0:axis=-axis
	var right:=Vector3.UP.cross(axis).normalized()
	correction=Basis(right,Vector3.UP,axis).inverse()
	anchor=bounds.get_center()-axis*long_size*0.29
	anchor.y=bounds.position.y+bounds.size.y*0.42
	model_scale=0.30/maxf(long_size,0.001)
	model.global_basis=correction.scaled(Vector3.ONE*model_scale)
	model.global_position=Vector3(0.55,0.94,-1.0)-model.global_basis*anchor
	model.hide()
	flash=OmniLight3D.new()
	stage.add_child(flash)
	flash.light_color=Color("#ffd6a0")
	flash.light_energy=1.4
	flash.omni_range=2.0
	flash.hide()
	print("WEAPON_MODEL_OK ",entries.size()," mesh parts ",bounds)
	return true

func toggle() -> void:
	if busy():return
	if equipped:holster()
	else:
		equipped=true
		acquired=true
		model.show()
		rig.play_clip("weapon_idle",1.0,true)
		print("WEAPON_EQUIP")

func holster() -> void:
	equipped=false
	aiming=false
	reloading=false
	timer=0
	model.hide()
	rig.play_clip("idle",1.0,true)

func toggle_aim() -> void:
	if equipped and not busy():
		aiming=not aiming
		rig.play_clip("weapon_aim" if aiming else "weapon_idle",1.0,true)
		print("WEAPON_AIM ",aiming)

func busy() -> bool:
	return equipped and timer>0

func fire(camera: Camera3D) -> bool:
	if not equipped or busy() or ammo<=0:return false
	ammo-=1
	fire_count+=1
	rig.play_clip("weapon_fire",1.0,true)
	timer=maxf(0.23,rig.player.get_animation("weapon_fire").length)
	flash_time=0.065
	var from:=camera.global_position if aiming else player.global_position+Vector3.UP*1.35
	var dir: Vector3=-camera.global_basis.z if aiming else visual.global_basis.z.normalized()
	var q:=PhysicsRayQueryParameters3D.create(from,from+dir*45.0)
	q.exclude=[player.get_rid()]
	var hit:=player.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider==combat.dummy_body:combat.virtual_hit(20)
	print("WEAPON_FIRE virtual ammo=",ammo)
	return true

func reload() -> bool:
	if not equipped or busy() or reserve<=0 or ammo>=8:return false
	reloading=true
	rig.play_clip("weapon_reload",1.0,true)
	timer=rig.player.get_animation("weapon_reload").length
	print("WEAPON_RELOAD_START")
	return true

func tick(delta: float) -> void:
	if flash_time>0:
		flash_time=maxf(0,flash_time-delta)
		flash.visible=flash_time>0
	if timer<=0:return
	timer=maxf(0,timer-delta)
	if timer<=0:
		if reloading:
			var n:=mini(8-ammo,reserve)
			ammo+=n
			reserve-=n
			reloading=false
			reload_count+=1
			print("WEAPON_RELOAD_OK ",ammo)
		rig.play_clip("weapon_aim" if aiming else "weapon_idle",1.0,true)

func update_visual() -> void:
	if not equipped:return
	var sk: Skeleton3D=rig.skeleton
	var index:=sk.find_bone("Bip01 R Hand")
	if index<0:return
	var hand:=sk.global_transform*sk.get_bone_global_pose(index)
	var facing:=visual.global_basis.z.normalized()
	var right:=Vector3.UP.cross(facing).normalized()
	var world_basis:=Basis(right,Vector3.UP,facing)
	model.global_basis=(world_basis*correction).scaled(Vector3.ONE*model_scale)
	model.global_position=hand.origin-model.global_basis*anchor
	flash.global_position=hand.origin+facing*0.22

func status_text() -> String:
	return ("RELOADING" if reloading else ("AIMING" if aiming else "EQUIPPED"))+"   |   "+str(ammo)+" / "+str(reserve)+"   |   Virtual target "+str(combat.health)

func reset() -> void:
	holster()
	ammo=8
	reserve=32
	fire_count=0
	reload_count=0
