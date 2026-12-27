extends Node

const ATTACKS := ["punch","punch_cross","hook"]
const PLAY_RATE := {"punch":1.0,"punch_cross":1.0,"hook":0.92,"front_kick":1.2,"roundhouse":1.2}
const DAMAGE := {"punch":12,"punch_cross":17,"hook":24,"front_kick":20,"roundhouse":30}
var player: CharacterBody3D
var visual: Node3D
var rig: Node
var dummy: Node3D
var dummy_anim: AnimationPlayer
var dummy_body: StaticBody3D
var dummy_label: Label3D
var health:=100
var hit_count:=0
var miss_count:=0
var combo_index:=0
var clip:=""
var timer:=0.0
var duration:=0.0
var buffered:=""
var kick_index:=0
var did_hit:=false
var reaction_timer:=0.0
var guard_time:=0.0
var previous_hands: Array[Vector3]=[]
var info:="ATTACK: Jab / cross / hook"

func configure(p: CharacterBody3D,v: Node3D,r: Node,pack: PackedScene) -> void:
	player=p
	visual=v
	rig=r
	dummy=pack.instantiate() as Node3D
	get_parent().add_child(dummy)
	dummy.position=Vector3(-3.5,0,-3.5)
	dummy.rotation.y=PI
	dummy_anim=dummy.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
	dummy_anim.get_animation("idle").loop_mode=Animation.LOOP_LINEAR
	dummy_anim.play("idle")
	dummy_body=StaticBody3D.new()
	dummy.add_child(dummy_body)
	var collider:=CollisionShape3D.new()
	var capsule:=CapsuleShape3D.new()
	capsule.height=1.75
	capsule.radius=0.29
	collider.shape=capsule
	collider.position.y=0.875
	dummy_body.add_child(collider)
	dummy_label=Label3D.new()
	dummy_label.position=Vector3(0,2.05,0)
	dummy_label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	dummy_label.font_size=36
	dummy_label.modulate=Color("#ffdf9c")
	dummy.add_child(dummy_label)
	refresh()

func busy() -> bool:
	return timer>0.0

func start(requested: String,direction: Vector3) -> bool:
	var choice:=requested
	if choice.is_empty() or choice=="PUNCH":
		choice=ATTACKS[combo_index]
		combo_index=(combo_index+1)%ATTACKS.size()
	elif choice=="KICK":
		choice=["front_kick","roundhouse"][kick_index]
		kick_index=(kick_index+1)%2
	if busy():
		# Preserve the exact attack request, including kicks.
		buffered=choice
		return true
	if not DAMAGE.has(choice):return false
	var to:=dummy.global_position-player.global_position
	to.y=0
	if to.length()<1.8 and to.length()>0.01 and to.normalized().dot(direction.normalized())>0.15:
		visual.rotation.y=atan2(to.x,to.z)
	var rate: float=PLAY_RATE.get(choice,1.0)
	if not rig.play_clip(choice,rate,true):return false
	clip=choice
	duration=rig.player.get_animation(clip).length/rate
	timer=duration
	buffered=""
	did_hit=false
	previous_hands=hands()
	info="ATTACK: "+("SIDE KICK" if clip=="roundhouse" else clip.to_upper())
	print("STRIKE_START ",clip)
	return true

func hands() -> Array[Vector3]:
	var result: Array[Vector3]=[]
	var sk: Skeleton3D=rig.skeleton
	var sides: Array[String]=["L","R"]
	if clip=="punch" or clip=="hook":sides=["L"]
	elif clip=="punch_cross":sides=["R"]
	for side in sides:
		var index:=sk.find_bone("Bip01 "+side+(" Toe0" if clip in ["front_kick","roundhouse"] else " Hand"))
		if index>=0:
			var point: Vector3=sk.global_transform*sk.get_bone_global_pose(index).origin
			if clip not in ["front_kick","roundhouse"]:
				var finger:=sk.find_bone("Bip01 "+side+" Finger2")
				if finger>=0:
					var knuckle: Vector3=sk.global_transform*sk.get_bone_global_pose(finger).origin
					point=point.lerp(knuckle,0.78)
			result.append(point)
	return result

func contact(old: Vector3,now: Vector3) -> bool:
	# Swept fist segment against the target's chest/head volume.
	var to:=dummy.global_position-player.global_position
	to.y=0
	if to.length()>(1.8 if clip in ["front_kick","roundhouse"] else 1.55) or to.length()<0.01:return false
	var face:=visual.global_basis.z.normalized()
	if face.dot(to.normalized())<0.3:return false
	for height in ([0.46,0.70,0.94,1.18,1.42,1.65] if clip in ["front_kick","roundhouse"] else [0.92,1.16,1.40,1.61]):
		var center: Vector3=dummy.global_position+Vector3.UP*float(height)
		var nearest:=Geometry3D.get_closest_point_to_segment(center,old,now)
		if nearest.distance_to(center)>0.43:continue
		var query:=PhysicsRayQueryParameters3D.create(nearest,center)
		query.exclude=[player.get_rid(),dummy_body.get_rid()]
		if player.get_world_3d().direct_space_state.intersect_ray(query).is_empty():return true
	return false

func tick(delta: float) -> void:
	guard_time=maxf(0,guard_time-delta)
	if reaction_timer>0:
		reaction_timer=maxf(0,reaction_timer-delta)
		if reaction_timer<=0:
			dummy_anim.play("idle",0.12)
	if not busy():return
	timer=maxf(0,timer-delta)
	var progress:=1.0-timer/maxf(duration,0.01)
	var current:=hands()
	if not did_hit and progress>0.10 and progress<0.87 and current.size()==previous_hands.size():
		for i in current.size():
			if contact(previous_hands[i],current[i]):
				did_hit=true
				health=maxi(0,health-int(DAMAGE[clip]))
				hit_count+=1
				var reaction:="hit_heavy" if clip in ["hook","roundhouse"] else ("hit_head" if clip=="punch_cross" else "hit_chest")
				dummy.rotation.y=atan2(player.position.x-dummy.position.x,player.position.z-dummy.position.z)
				dummy_anim.play(reaction,0.05)
				reaction_timer=dummy_anim.get_animation(reaction).length
				info="HIT • "+("SIDE KICK" if clip=="roundhouse" else clip.to_upper())+"  -"+str(DAMAGE[clip])
				print("STRIKE_HIT ",clip," health=",health)
				refresh()
				break
	previous_hands=current
	if timer<=0:
		if not did_hit:
			miss_count+=1
			info="MISS • "+clip.to_upper()
			print("STRIKE_MISS ",clip)
		if not buffered.is_empty():
			var next:=buffered
			buffered=""
			start(next,visual.global_basis.z)
		else:
			guard_time=1.35
			rig.play_clip("combat_guard",1.0,true)

func projectile_hit() -> void:
	if health<=0:return
	health=maxi(0,health-25)
	hit_count+=1
	dummy_anim.play("hit_chest",0.07)
	reaction_timer=dummy_anim.get_animation("hit_chest").length
	info="TARGET HIT"
	refresh()

func refresh() -> void:
	dummy_label.text="SPARRING TARGET  "+str(health)+"/100"
	if health<=0:dummy_label.text="TARGET DEPLETED • RESET"

func status_text() -> String:
	return info+"   |   Target "+str(health)+"/100   |   Hits "+str(hit_count)

func reset() -> void:
	health=100
	hit_count=0
	miss_count=0
	timer=0
	buffered=""
	did_hit=false
	combo_index=0
	kick_index=0
	info="ATTACK: Jab / cross / hook"
	reaction_timer=0
	guard_time=0
	dummy_anim.play("idle")
	refresh()
