extends Node

# Model-independent semantic action IDs. A compatible character only needs a
# skeleton and its own imported animation library with these named clips.
const ACTIONS := {
	"wave":{"clip":"wave","label":"Wave","seconds":0.0},
	"talk":{"clip":"talk","label":"Talk","seconds":4.0},
	"listen":{"clip":"listen","label":"Listen","seconds":4.0},
	"look":{"clip":"idle_look_around","label":"Look around","seconds":0.0},
	"yawn":{"clip":"yawn","label":"Yawn","seconds":0.0},
	"phone":{"clip":"phone_talk","label":"Phone call","seconds":5.0},
	"text":{"clip":"phone_text","label":"Text message","seconds":5.0},
	"drink":{"clip":"drink","label":"Drink","seconds":5.0},
	"knock":{"clip":"knock_door","label":"Knock","seconds":0.0},
	"work":{"clip":"work_table","label":"Work","seconds":5.0},
	"read":{"clip":"newspaper","label":"Read","seconds":5.0},
	"punch":{"clip":"punch","label":"Punch","seconds":0.0},
	"cross":{"clip":"punch_cross","label":"Cross punch","seconds":0.0},
	"hook":{"clip":"hook","label":"Hook punch","seconds":0.0},
	"front_kick":{"clip":"front_kick","label":"Front kick","seconds":0.0},
	"roundhouse":{"clip":"roundhouse","label":"Roundhouse kick","seconds":0.0},
	"throw":{"clip":"throw_overhand","label":"Throw carried crate","seconds":0.0},
	"roll":{"clip":"roll","label":"Dodge roll","seconds":0.0},
	"pickup":{"clip":"pickup","label":"Pick up / drop","seconds":0.0}
}
var player: AnimationPlayer
var skeleton: Skeleton3D
var mapping: Dictionary = {}
var current := ""

func bind(model: Node, overrides: Dictionary = {}) -> bool:
	var players := model.find_children("*","AnimationPlayer",true,false)
	var rigs := model.find_children("*","Skeleton3D",true,false)
	if players.is_empty() or rigs.is_empty():
		return false
	player=players[0] as AnimationPlayer
	skeleton=rigs[0] as Skeleton3D
	mapping.clear()
	current=""
	for key in ACTIONS:
		var clip: String = str(overrides.get(key,ACTIONS[key]["clip"]))
		if player.has_animation(clip):
			mapping[key]=clip
	for clip in player.get_animation_list():
		player.get_animation(clip).loop_mode=Animation.LOOP_LINEAR if clip in [&"idle",&"walk",&"stroll",&"idle_breathe",&"run",&"sprint",&"crouch_idle",&"crouch_walk",&"jump_air",&"carry",&"carry_idle",&"pistol_idle",&"pistol_aim",&"armed_walk",&"combat_guard"] else Animation.LOOP_NONE
	return player.has_animation("idle") and player.has_animation("walk") and player.has_animation("stroll")

func available_actions() -> Array[String]:
	var keys: Array[String] = []
	for key in ACTIONS:
		if mapping.has(key):
			keys.append(key)
	return keys

func label_for(key: String) -> String:
	return ACTIONS[key]["label"]

func clip_for(key: String) -> String:
	return mapping.get(key,"")

func duration_for(key: String) -> float:
	var clip := clip_for(key)
	if clip.is_empty(): return 0.0
	var seconds := float(ACTIONS[key]["seconds"])
	return minf(seconds,player.get_animation(clip).length) if seconds>0 else player.get_animation(clip).length

func play_clip(clip: String,speed: float=1.0,restart: bool=false) -> bool:
	if player==null or not player.has_animation(clip):
		return false
	if current!=clip or restart or not player.is_playing():
		if restart and current==clip: player.stop()
		var blend:=0.16
		if clip in ["punch","punch_cross","hook","front_kick","roundhouse"]:blend=0.045
		elif clip=="combat_guard":blend=0.09
		player.play(clip,blend,1.0)
		current=clip
	player.speed_scale=speed
	return true

func perform(key: String) -> bool:
	var clip := clip_for(key)
	return not clip.is_empty() and play_clip(clip,1.0,true)
