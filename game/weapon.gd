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
var hand_local_mount:=Transform3D.IDENTITY
var hand_calibrated:=false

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
	# Select one complete original display variant; never scale the entire collection.
	var meshes: Array[MeshInstance3D]=[]
	for node in imported.find_children("*","MeshInstance3D",true,false):
		var m:=node as MeshInstance3D
		if m.mesh!=null:meshes.append(m)
	if meshes.is_empty():return false
	var main: MeshInstance3D=meshes[0]
	var largest:=0.0
	for m in meshes:
		var box: AABB=m.global_transform*m.get_aabb()
		print("PISTOL_SOURCE_PART ",m.name," center=",box.get_center()," size=",box.size)
		var label:=str(m.name).to_lower()
		if label.contains("bullet") or label.contains("cartridge") or label.contains("magazine") or label.contains("mag_"):continue
		var sorted_sizes: Array[float]=[box.size.x,box.size.y,box.size.z]
		sorted_sizes.sort()
		var measure:=sorted_sizes[1]*sorted_sizes[2]
		if measure>largest:
			largest=measure
			main=m
	var anchor: AABB=main.global_transform*main.get_aabb()
	var bounds:=anchor
	var chosen: Array[MeshInstance3D]=[main]
	for m in meshes:
		if m==main:continue
		var box: AABB=m.global_transform*m.get_aabb()
		var label:=str(m.name).to_lower()
		var near:=anchor.grow(anchor.size.length()*0.10).intersects(box)
		if not near or label.contains("bullet") or label.contains("cartridge") or label.contains("ammo"):
			m.hide()
			continue
		if box.size.length()>anchor.size.length()*0.82 and box.get_center().distance_to(anchor.get_center())>anchor.size.length()*0.23:
			m.hide()
			continue
		chosen.append(m)
		bounds=bounds.merge(box)
	var points: Array[Vector3]=[]
	for m in chosen:
		for surface in m.mesh.get_surface_count():
			var arrays:=m.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			var stride:=maxi(1,int(vertices.size()/2400))
			for i in range(0,vertices.size(),stride):
				points.append(m.global_transform*vertices[i])
	if points.size()<20:return false
	mesh_count=chosen.size()
	# Infer upright orientation from selected geometry, including side-laid assets.
	var axes: Array[int]=[0,1,2]
	axes.sort_custom(func(i: int,j: int):return bounds.size[i]>bounds.size[j])
	var forward:=Vector3.ZERO
	forward[axes[0]]=1
	var up:=Vector3.ZERO
	up[axes[1]]=1
	var center:=bounds.get_center()
	var upper_min:=INF
	var upper_max:=-INF
	var lower_min:=INF
	var lower_max:=-INF
	for pt in points:
		var along: float=(pt-center).dot(forward)
		if (pt-center).dot(up)>bounds.size[axes[1]]*0.18:
			upper_min=minf(upper_min,along)
			upper_max=maxf(upper_max,along)
		elif (pt-center).dot(up)<-bounds.size[axes[1]]*0.18:
			lower_min=minf(lower_min,along)
			lower_max=maxf(lower_max,along)
	if upper_max-upper_min<lower_max-lower_min:up=-up
	var lower_center:=0.0
	var lower_count:=0
	for pt in points:
		if (pt-center).dot(up)<-bounds.size[axes[1]]*0.15:
			lower_center+=(pt-center).dot(forward)
			lower_count+=1
	if lower_count>0 and lower_center/float(lower_count)>0:forward=-forward
	var right:=up.cross(forward).normalized()
	var source_basis:=Basis(right,up,forward)
	var factor:=0.25/bounds.size[axes[0]]
	base_basis=source_basis.inverse().scaled(Vector3.ONE*factor)
	var lower_points: Array[Vector3]=[]
	var transformed_bounds:=AABB()
	var first:=true
	for pt in points:
		var q:=base_basis*pt
		transformed_bounds=AABB(q,Vector3.ZERO) if first else transformed_bounds.expand(q)
		first=false
		if (pt-center).dot(up)<-bounds.size[axes[1]]*0.14:lower_points.append(q)
	var grip_center:=Vector3.ZERO
	for q in lower_points:grip_center+=q
	if lower_points.is_empty():grip_center=transformed_bounds.get_center()
	else:grip_center/=float(lower_points.size())
	grip=grip_center+Vector3.UP*transformed_bounds.size.y*0.12
	imported.basis=base_basis
	imported.position=-grip
	print("PISTOL_VISUAL_MOUNT selected=",mesh_count," size=",transformed_bounds.size," grip=",grip," axis=",forward," up=",up)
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
	calibrate_mount()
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

func hand_transform() -> Transform3D:
	var sk: Skeleton3D=rig.skeleton
	var index:=sk.find_bone("Bip01 R Hand")
	if index<0:return Transform3D.IDENTITY
	var pose: Transform3D=sk.global_transform*sk.get_bone_global_pose(index)
	return Transform3D(pose.basis.orthonormalized(),pose.origin)

func calibrate_mount() -> void:
	var ap: AnimationPlayer=rig.player
	ap.play("pistol_aim",0)
	ap.advance(0)
	ap.seek(ap.get_animation("pistol_aim").length*0.5,true)
	rig.skeleton.force_update_all_bone_transforms()
	var hand:=hand_transform()
	var sk: Skeleton3D=rig.skeleton
	var i:=sk.find_bone("Bip01 R Finger1")
	var p:=sk.find_bone("Bip01 R Finger4")
	var palm:=hand.origin
	if i>=0 and p>=0:
		var a: Vector3=(sk.global_transform*sk.get_bone_global_pose(i)).origin
		var b: Vector3=(sk.global_transform*sk.get_bone_global_pose(p)).origin
		palm=palm.lerp((a+b)*0.5,0.65)
	var forward:=visual.global_basis.z.normalized()
	var frame:=Basis.looking_at(forward,Vector3.UP,true)
	hand_local_mount=hand.affine_inverse()*Transform3D(frame,palm)
	hand_calibrated=true
	ap.stop()
	print("PISTOL_HAND_SOCKET_OK ",hand_local_mount.origin)

func update_pose(_cam: Camera3D) -> void:
	if not equipped or not hand_calibrated:return
	model.global_transform=hand_transform()*hand_local_mount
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
