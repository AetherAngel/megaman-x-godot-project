extends Node2D
## [STATES · BATCH 0 — VALIDAÇÃO TEMPORÁRIA — remover ao fim da tarefa de States]
##
## Baseline de comportamento da StateMachine do Player e dos States do recorte (movimento).
## NÃO testa nada novo: congela o que já funciona, para que as próximas mudanças (lote A4b de
## correções, resolvedor de intenção, migração da fatia 1) provem que não quebraram nada.
## Mesmo molde do HitboxBaseline / harness da A2.
##
## COMO USAR
##   1. Copie esta pasta para res://_states_validation/ e rode StatesBaseline.tscn (F6).
##      Também roda por linha de comando:
##        godot --headless --path . res://_states_validation/StatesBaseline.tscn -- label=baseline
##   2. O resultado aparece no Output e em user://states_<label>.txt (o caminho é impresso).
##   3. BASELINE: rode ANTES de qualquer mudança de código (label = baseline).
##      Depois de cada lote, mude o label no Inspector (ex.: a4b) e rode de novo: o harness
##      compara sozinho os cenários [REG] com o baseline e imprime o diff.
##      NUNCA regenere o baseline depois de mudar código: isso esconderia a regressão.
##
##   [REG]  regressão: o transcript tem que ser IDÊNTICO ao baseline, ou igual ao arquivo
##          states_<label>_esperado.txt do lote (as mudanças que o lote DECLAROU e que foram
##          revisadas). Qualquer outra diferença é REGRESSÃO. Sem esse arquivo, toda mudança é regressão.
##   [CHK]  auto-verificação do próprio harness: deve dar PASS já no baseline.
##
## O QUE É OBSERVADO (o contrato que os lotes não podem alterar sem avisar)
##   EVT  cada State em que o jogador entra (com posição/velocidade) e um snapshot a cada 10 ticks.
##   ACT  cada chamada na fronteira: StateMachine.change_state (com aninhamento), VisualLibrary
##        (play_state / set_anim_level), FXComponent, Player.change_animation_set.
##   END  como o cenário terminou.
##   DAT  o grafo ESTÁTICO de transições (change_state("X") de cada script de State) e a config.
##
## COMO É DETERMINÍSTICO
##   O Player é um FakePlayer (extends Player) SEM a _ready() do pai, com os States REAIS da
##   player.tscn. Física em ticks fixos (physics_frame), input injetado por Input.action_press,
##   relógio do InputManager conduzido à mão (_process(DT)), animação do Sprite avançada à mão.
##   O modo de input é reafirmado a cada tick (o boot do GameManager o derruba 0,5 s após iniciar).
##   Sem arte: SpriteFrames sintético, dados de personagem/armadura sintéticos (assim o resultado
##   não depende de quais assets existem na máquina). Sem sorteio, sem relógio.
##
## PONTOS DE OBSERVAÇÃO (se um lote mover algo daqui, este é o único lugar a adaptar)
##   TracedSM sobrescreve StateMachine.change_state só para registrar e chama o original (super).
##   SpyVL / SpyFX substituem VisualLibrary / FXComponent só para registrar as chamadas.
##   FakePlayer._process_state replica o Player._process_state SEM ArmorManager.sync_frame.

@export var label: String = "baseline"

## Passo de física do projeto (o relógio do InputManager é conduzido com ele).
var DT: float = 1.0 / float(Engine.physics_ticks_per_second)

const BASELINE_LABEL: String = "baseline"
const FLOOR_Y: float = 200.0
const FEET: float = 22.0            # distância origem do Player -> pés (feet_offset_y padrão)
const ANIM_TICKS: int = 30          # duração das animações não-loop do Sprite falso
const SETTLE_TICKS: int = 4         # ticks para o Player assentar no chão antes do cenário
const STATES_DIR: String = "res://player/states"
const EXPECTED_DIR: String = "res://_states_validation"
const INTRO_SCRIPT: String = "res://player/intro.gd"
const SNAP_EVERY: int = 10
const TRACE_PREFIXES: Array[String] = ["EVT|", "ACT|", "END|", "DAT|"]
const LOOPING_ANIMS: Array[String] = ["idle", "walk", "run", "fall", "hover"]
const ALL_ANIMS: Array[String] = ["idle", "walk", "run", "fall", "hover", "jump", "jumptoidle",
		"land", "dash", "airdash", "wallkick", "wallslide", "shoot", "equip", "attack1", "unequip", "technique"]
const ACTIONS: Array[String] = ["move_left", "move_right", "jump", "shoot", "dash", "move_up", "move_down", "special_weapon"]


# ============================================================
# Espiões e ator falso
# ============================================================

## VisualLibrary falso: só registra (e imita o efeito mínimo no Sprite: toca a animação de mesmo nome).
class SpyVL extends "res://autoload/VisualLibrary.gd":
	var sink: Callable = Callable()
	var host: Node2D = null

	func play_state(state_name: String) -> void:
		if sink.is_valid():
			sink.call("ACT", "vl.play_state|name=%s" % state_name)
		_mimic(state_name.to_lower())

	func set_anim_level(state_name: String, level: int) -> void:
		if sink.is_valid():
			sink.call("ACT", "vl.set_anim_level|state=%s|level=%d" % [state_name, level])

	func _mimic(anim: String) -> void:
		var s: AnimatedSprite2D = host.get("sprite") as AnimatedSprite2D
		if s and s.sprite_frames and s.sprite_frames.has_animation(anim):
			s.play(anim)


## FXComponent falso: só registra.
class SpyFX extends FXComponent:
	var sink: Callable = Callable()
	var _last_level: Dictionary = {}

	func _log(body: String) -> void:
		if sink.is_valid():
			sink.call("ACT", body)

	func start(fx_name: String) -> void:
		_log("fx.start|name=%s" % fx_name)

	func stop(fx_name: String) -> void:
		_last_level.erase(fx_name)
		_log("fx.stop|name=%s" % fx_name)

	## O Hover chama set_level todo tick (idempotente): só registra quando o valor MUDA.
	func set_level(fx_name: String, level: int, facing_right: bool = true) -> void:
		var key: String = "%d|%s" % [level, str(facing_right)]
		if _last_level.get(fx_name, "") == key:
			return
		_last_level[fx_name] = key
		_log("fx.set_level|name=%s|level=%d|right=%s" % [fx_name, level, str(facing_right)])

	func set_stationary_position(fx_name: String, _pos: Vector2) -> void:
		_log("fx.set_stationary_position|name=%s" % fx_name)

	func get_stationary(fx_name: String) -> StationaryFX:
		_log("fx.get_stationary|name=%s" % fx_name)
		return null


## StateMachine real + registro de cada change_state (inclusive os aninhados).
class TracedSM extends StateMachine:
	var sink: Callable = Callable()

	func change_state(new_state_name: String) -> void:
		var from_name: String = current_state_name
		if sink.is_valid():
			sink.call("ACT", "sm.change_state|req=%s|from=%s" % [new_state_name, from_name])
		super.change_state(new_state_name)
		if sink.is_valid():
			sink.call("ACT", "sm.done|req=%s|cur=%s" % [new_state_name, current_state_name])


## Player real (Player.gd) sem a _ready() do pai (que carregaria personagem, intro, HUD...).
class FakePlayer extends Player:
	var sink: Callable = Callable()

	func _ready() -> void:
		pass   # de propósito: a _ready() do Player não roda; o harness monta tudo à mão

	## Igual ao Player._process_state, SEM ArmorManager.sync_frame (visual de armadura).
	func _process_state(delta: float) -> void:
		if state_machine:
			state_machine.process_state(delta)
		wall_slide_cooldown = maxf(0.0, wall_slide_cooldown - delta)
		wall_kick_grace = maxf(0.0, wall_kick_grace - delta)

	## Sem carregar arte: só registra.
	func change_animation_set(action: String) -> void:
		if sink.is_valid():
			sink.call("ACT", "player.change_animation_set|action=%s" % action)


## Intenção roteirizada: o harness decide o que o jogador "quer", sem Input real.
class ScriptedIntent extends PlayerIntent:
	var direction: float = 0.0
	var jump: bool = false
	var dash: bool = false
	var attack: bool = false
	var special: bool = false

	func move_direction() -> float: return direction
	func wants_jump() -> bool: return jump
	func wants_dash() -> bool: return dash
	func wants_attack() -> bool: return attack
	func wants_special_weapon() -> bool: return special


## Entrada falsa para testar o TechniqueResolver sem simulação (B12b): o que foi apertado e o que está segurado.
class FakeInput extends RefCounted:
	var just: Array[String] = []
	var held: Array[String] = []

	func action_just_pressed(action: String) -> bool:
		return just.has(action)

	func action_held(action: String) -> bool:
		return held.has(action)


## Fonte de flags falsa (requires_flag): uma variável booleana, como o can_double_jump do Player.
class FakeFlags extends RefCounted:
	var can_double_jump: bool = true


## Alvo falso da hitbox (B12): registra o que o HitBus entrega a take_damage(), como Boss/Enemy.
class FakeTarget extends CharacterBody2D:
	var received: Array[Dictionary] = []

	func take_damage(value: float, inflicter: Node) -> void:
		received.append({"value": value, "type": inflicter.get_damage_type_id(), "tag": inflicter.get_damage_tag()})


# ============================================================
# Estado do harness
# ============================================================

var _lines: PackedStringArray = []
var _order: Array[String] = []
var _groups: Dictionary = {}
var _sid: String = ""
var _tick: int = 0
var _pass: int = 0
var _fail: int = 0
var _world: Node2D = null
var _last_state: String = ""
var _seen: Array[String] = []              # "A>B" de todas as transições observadas
var _anim_ticks: int = 0
var _last_anim: String = ""
var _last_playing: bool = false
var _saved: Dictionary = {}
var _tl: Array = []                        # linha do tempo observada do último _sim: [[tick, estado], ...]
var _tl_end: int = 0                       # nº de ticks do último _sim
var _held: Dictionary = {}                 # ações que o HARNESS mantém pressionadas (para vigiar interferência externa)
var _drift: Array[String] = []             # ocorrências em que o Input discordou do que o harness fez
var _drift_seen: Dictionary = {}           # (cenário|ação) já relatado, para não repetir
var _focus_lost: int = 0                   # vezes em que a janela perdeu o foco durante a execução
var _regressions: int = 0                  # regressões da comparação com o baseline (para o resultado geral)
var _input_flips: int = 0                  # vezes em que o modo de input foi derrubado de fora (boot do jogo)
var _baseline_missing: bool = false        # label != baseline e o states_baseline.txt não existe: a comparação NÃO foi feita


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("label="):
			label = a.substr(6)
	_save_env()
	get_window().focus_exited.connect(func() -> void: _focus_lost += 1)
	await get_tree().physics_frame
	await _run_all()
	_finish()
	_restore_env()
	get_tree().quit()


# ============================================================
# Infra (mesmo molde do HitboxBaseline)
# ============================================================

## ATENÇÃO: os grupos usam Array (por referência). (dict[...] as PackedStringArray).append()
## acrescenta numa CÓPIA no Godot 4.6 e deixaria o grupo vazio: a comparação ficaria cega.
func _emit(line: String) -> void:
	_lines.append(line)
	if _groups.has(_sid):
		var arr: Array = _groups[_sid]["lines"]
		arr.append(line)


func _sink(kind: String, body: String) -> void:
	_emit("%s|t=%d|%s" % [kind, _tick, body])


func _scenario(sid: String, tag: String, body: Callable) -> void:
	_sid = sid
	_order.append(sid)
	_groups[sid] = {"tag": tag, "lines": []}
	_lines.append("=== %s [%s] ===" % [sid, tag])
	await body.call()
	_clean()
	await get_tree().physics_frame


func _expect(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
	var line := "ASSERT|%s|%s|%s" % [test_name, "PASS" if cond else "FAIL", detail]
	_lines.append(line)
	print(line)


func _clean() -> void:
	for a in ACTIONS:
		_release(a)
	InputManager.shoot_buffer = 0.0
	InputManager.jump_buffer = 0.0
	if is_instance_valid(_world):
		_world.queue_free()
	_world = null


## O harness mexe em estado global (autoloads, Input): guarda e devolve no fim.
func _save_env() -> void:
	_saved = {
		"mode": GameManager.current_input_mode,
		"can": InputManager.can_process_player_input,
		"player": GameManager.current_player,
		"im_process": InputManager.is_processing(),
	}


func _restore_env() -> void:
	for a in ACTIONS:
		Input.action_release(a)
	GameManager.current_input_mode = _saved["mode"]
	InputManager.can_process_player_input = _saved["can"]
	GameManager.current_player = _saved["player"]
	InputManager.set_process(_saved["im_process"])


# ============================================================
# Montagem do mundo e do Player falso
# ============================================================

func _new_world() -> Node2D:
	var w := Node2D.new()
	w.name = "World"
	add_child(w)
	var floor_body := StaticBody2D.new()
	floor_body.name = "Floor"
	var shp := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(8000.0, 40.0)
	shp.shape = rect
	floor_body.add_child(shp)
	floor_body.position = Vector2(0.0, FLOOR_Y + 20.0)   # topo do chão em FLOOR_Y
	w.add_child(floor_body)
	return w


func _make_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	for a in ALL_ANIMS:
		sf.add_animation(a)
		sf.set_animation_loop(a, LOOPING_ANIMS.has(a))
		sf.set_animation_speed(a, 12.0)
		var tex := PlaceholderTexture2D.new()
		for i in 6:
			sf.add_frame(a, tex)
	return sf


func _make_character(char_id: String) -> PlayerCharacterData:
	var c := PlayerCharacterData.new()
	c.character_id = StringName(char_id)
	c.default_weapon = "saber" if char_id == "Zero" else "buster"
	if char_id == "Zero":
		var atk := AttackData.new()          # 1 golpe: attack1 -> unequip (dados sintéticos)
		atk.set_name = "attack"
		atk.animation_name = "attack1"
		atk.unequip_animation = "unequip"
		atk.unlocked = true
		var tree := SkillTree.new()
		tree.basic_combo.append(atk)
		c.skill_tree = tree
	return c


func _make_armor(flags: Dictionary, techniques: Array = [], lists: Dictionary = {}) -> ArmorData:
	var a := ArmorData.new()
	a.has_air_dash = bool(flags.get("air_dash", true))
	a.has_double_jump = bool(flags.get("double_jump", false))
	a.can_wall_kick = bool(flags.get("wall_kick", true))
	for t in techniques:
		a.ground_techniques.append(t)
	for t in lists.get("air", []):
		a.air_techniques.append(t)
	for t in lists.get("dash", []):
		a.dash_techniques.append(t)
	for t in lists.get("wall", []):
		a.wall_techniques.append(t)
	return a


## Monta o FakePlayer com os States REAIS da player.tscn (exports já configurados na cena).
func _build_player(char_id: String, armor_flags: Dictionary, techniques: Array = [], tech_timeout: float = 3.0, lists: Dictionary = {}) -> FakePlayer:
	var scene: PackedScene = load("res://player/player.tscn")
	var real: Node = scene.instantiate()

	var p := FakePlayer.new()
	p.name = "Player"
	for k in ["ground_acceleration", "max_fall_speed", "speed", "dash_speed", "jump_velocity",
			"gravity", "air_control_multiplier", "air_acceleration", "jump_gravity_multiplier",
			"fall_gravity_multiplier", "collision_layer", "collision_mask"]:
		p.set(k, real.get(k))

	var spr := AnimatedSprite2D.new()
	spr.name = "Sprite"
	spr.sprite_frames = _make_frames()
	spr.process_mode = Node.PROCESS_MODE_DISABLED   # os frames são avançados à mão
	p.add_child(spr)
	for n in ["ArmorLayerHead", "ArmorLayerBody", "ArmorLayerArms", "ArmorLayerLegs"]:
		var layer := AnimatedSprite2D.new()
		layer.name = n
		p.add_child(layer)
	for n in ["ArmBaseLayer", "BusterLayer", "ChargeSystem"]:
		var plain := Node.new()
		plain.name = n
		p.add_child(plain)
	for n in ["SpawnRight_idle", "SpawnLeft_idle", "SpawnRight_walk", "SpawnLeft_walk"]:
		var mk := Marker2D.new()
		mk.name = n
		p.add_child(mk)

	var ray := RayCast2D.new()
	ray.name = "WallRay"
	var real_ray: RayCast2D = real.get_node_or_null("WallRay") as RayCast2D
	if real_ray:
		ray.target_position = real_ray.target_position
		ray.collision_mask = real_ray.collision_mask
		ray.enabled = real_ray.enabled
	p.add_child(ray)

	var col := CollisionShape2D.new()
	col.name = "BodyCollision"
	var body := RectangleShape2D.new()
	body.size = Vector2(20.0, 32.0)
	col.shape = body
	col.position = Vector2(0.0, FEET - 16.0)
	p.add_child(col)

	var vl := SpyVL.new()
	vl.name = "VisualLibrary"
	vl.sink = _sink
	vl.host = p
	p.add_child(vl)

	var fx := SpyFX.new()
	fx.name = "FXComponent"
	fx.sink = _sink
	p.add_child(fx)

	var sm := TracedSM.new()
	sm.name = "StateMachine"
	sm.sink = _sink
	p.add_child(sm)
	var real_sm: Node = real.get_node("StateMachine")
	for c in real_sm.get_children():
		# Os nós de técnica da cena real carregam dado e arte REAIS (que o harness não tem): ficam de fora.
		# Só entram os TechniqueState sintéticos que o cenário monta (ver mais abaixo).
		var script_of_c: Script = c.get_script() as Script
		if script_of_c != null and script_of_c.resource_path == TECH_PATH_STATE:
			continue
		real_sm.remove_child(c)
		c.owner = null    # o owner apontava para a raiz da cena instanciada (descartada)
		sm.add_child(c)
	real.free()

	# B12: um TechniqueState por técnica, com o nome igual ao target_state (como o Daniel faz na player.tscn).
	var all_techniques: Array = techniques.duplicate()
	for key in lists:
		all_techniques.append_array(lists[key])
	for t in all_techniques:
		var node: Node = (load(TECH_PATH_STATE) as GDScript).new()
		node.name = StringName((t as TechniqueData).input.target_state)
		node.set("technique", t)
		node.set("safety_timeout", tech_timeout)
		sm.add_child(node)

	# FX do Dash são dado de arte: troca por defs vazios (sem sprite_frames não spawnam nada).
	var dash_node: Node = sm.get_node_or_null("Dash")
	if dash_node:
		dash_node.set("dash_spark_def", SpawnedParticleDef.new())
		var smoke := SpawnedParticleDef.new()
		smoke.marker_path = "SpawnRight_walk"
		dash_node.set("dash_smoke_def", smoke)

	p.sink = _sink
	p.current_character = _make_character(char_id)
	p.current_armor = _make_armor(armor_flags, techniques, lists)
	return p


# ============================================================
# Simulação de um cenário
# ============================================================

func _press(action: String) -> void:
	_held[action] = true
	Input.action_press(action)


func _release(action: String) -> void:
	_held[action] = false
	Input.action_release(action)


## O harness sabe o que pressionou. Se o Input discorda (tecla, mouse ou controle reais, ou troca de
## foco da janela), o cenário foi CONTAMINADO: relata, sem corrigir (re-pressionar criaria um
## just_pressed que o cenário não tem). Só a 1ª ocorrência por cenário e ação é guardada.
func _check_input_drift() -> void:
	for a in ACTIONS:
		var want: bool = bool(_held.get(a, false))
		if Input.is_action_pressed(a) == want:
			continue
		var key: String = "%s|%s" % [_sid, a]
		if _drift_seen.has(key):
			continue
		_drift_seen[key] = true
		_drift.append("%s: '%s' %s de fora no tick %d" % [_sid, a, "liberada" if want else "pressionada", _tick])


func _kin(h: FakePlayer) -> String:
	return "floor=%s|px=%.2f|py=%.2f|vx=%.3f|vy=%.3f|face=%s|anim=%s|playing=%s" % [
		str(h.is_on_floor()), h.global_position.x, h.global_position.y, h.velocity.x, h.velocity.y,
		"R" if h.facing_right else "L", String(h.sprite.animation), str(h.sprite.is_playing())]


func _observe(h: FakePlayer) -> void:
	var cur: String = h.state_machine.current_state_name
	if cur != _last_state:
		_seen.append("%s>%s" % [_last_state, cur])
		_tl.append([_tick, cur])
		_sink("EVT", "state=%s|prev=%s|%s" % [cur, _last_state, _kin(h)])
		_last_state = cur
	elif _tick > 0 and _tick % SNAP_EVERY == 0:
		_sink("EVT", "snap|state=%s|%s" % [cur, _kin(h)])


## Avança o Sprite falso 1 tick: não-loop termina após ANIM_TICKS (is_playing() vira false).
func _step_sprite(h: FakePlayer) -> void:
	var s: AnimatedSprite2D = h.sprite
	if s.is_playing():
		if String(s.animation) != _last_anim or not _last_playing:
			_anim_ticks = 0
		else:
			_anim_ticks += 1
		if _anim_ticks >= ANIM_TICKS and not s.sprite_frames.get_animation_loop(String(s.animation)):
			s.pause()
	_last_anim = String(s.animation)
	_last_playing = s.is_playing()


func _apply_events(events: Array, tick: int, h: FakePlayer) -> void:
	for e in events:
		if int(e[0]) != tick:
			continue
		match String(e[1]):
			"press":
				_press(String(e[2]))
			"release":
				_release(String(e[2]))
			"do":
				(e[2] as Callable).call(h)


## spec: char, armor{}, height (px acima do chão), start (State inicial), ticks, events [[tick,tipo,arg]],
##       setup (Callable(h) opcional, roda depois do initialize e antes do State inicial).
func _sim(spec: Dictionary) -> FakePlayer:
	var char_id: String = String(spec.get("char", "X"))
	var height: float = float(spec.get("height", 0.0))
	GameManager.current_player = char_id
	GameManager.current_input_mode = GameManager.InputMode.PLAYER
	InputManager.can_process_player_input = true
	InputManager.set_process(false)           # relógio do InputManager conduzido à mão
	InputManager.shoot_buffer = 0.0
	InputManager.jump_buffer = 0.0
	for a in ACTIONS:
		_release(a)

	_world = _new_world()
	var h: FakePlayer = _build_player(char_id, spec.get("armor", {}), spec.get("techniques", []), float(spec.get("tech_timeout", 3.0)), spec.get("tech_lists", {}))
	_world.add_child(h)
	h.global_position = Vector2(0.0, FLOOR_Y - FEET - height)

	if height <= 0.0:
		for i in SETTLE_TICKS:
			await get_tree().physics_frame      # assenta no chão (sem State ativo: process_state é no-op)
	h.velocity = Vector2.ZERO

	_tick = 0
	_tl = []
	_tl_end = int(spec.get("ticks", 60))
	_last_state = ""
	_anim_ticks = 0
	_last_anim = ""
	_last_playing = false
	h.state_machine.initialize(h)
	_emit("DAT|char=%s|armor=%s|height=%s|start=%s|ticks=%d" % [
		char_id, str(spec.get("armor", {})), str(height), String(spec.get("start", "Idle")), int(spec.get("ticks", 60))])
	if spec.has("setup"):
		(spec["setup"] as Callable).call(h)
	h.state_machine.change_state(String(spec.get("start", "Idle")))
	_observe(h)

	var events: Array = spec.get("events", [])
	var ticks: int = int(spec.get("ticks", 60))
	for i in ticks:
		await get_tree().physics_frame
		_observe(h)                              # resultado do tick anterior
		_tick = i + 1
		_apply_events(events, _tick, h)
		_pin_input_mode()                        # o boot do jogo (GameManager) pode derrubar o modo de input
		_check_input_drift()
		InputManager._process(DT)
		_step_sprite(h)
	await get_tree().physics_frame
	_observe(h)
	_emit("END|ticks=%d|state=%s|%s" % [ticks, h.state_machine.current_state_name, _kin(h)])
	h.set_physics_process(false)               # congela: a limpeza do cenário não gera ticks extras
	return h


## GameManager._ready() chama start_game_flow(): 0,5 s depois do boot o jogo vai para PLAYER_SELECT,
## o que põe o modo de input em MENU e can_process_player_input em false. Esse timer corre em
## paralelo ao harness (corrida entre o boot e o 1º cenário). Reafirmar o modo a cada tick faz
## o resultado independer de QUANDO o timer dispara.
func _pin_input_mode() -> void:
	if GameManager.current_input_mode != GameManager.InputMode.PLAYER or not InputManager.can_process_player_input:
		_input_flips += 1                        # só diagnóstico (console); não entra no transcript
	GameManager.current_input_mode = GameManager.InputMode.PLAYER
	InputManager.can_process_player_input = true


func _spec_run(spec: Dictionary) -> void:
	await _sim(spec)


# ============================================================
# Cenários
# ============================================================

func _run_all() -> void:
	await _scenario("REG_data_graph", "REG", _reg_data_graph)

	# -- movimento básico ----------------------------------------------------------------
	await _scenario("REG_idle_run_idle", "REG", _spec_run.bind(_spec_idle_run_idle()))
	await _scenario("REG_fall_land_idle", "REG", _spec_run.bind({"height": 60.0, "start": "Fall", "ticks": 90}))
	await _scenario("REG_fall_land_run", "REG", _spec_run.bind({"height": 60.0, "start": "Fall", "ticks": 90,
		"events": [[1, "press", "move_right"]]}))
	await _scenario("REG_jump_land", "REG", _spec_run.bind({"ticks": 120,
		"events": [[5, "press", "jump"], [20, "release", "jump"]]}))

	# -- Dash (fim do Dash: Idle / Run / Fall; achado 9) --------------------------------
	await _scenario("REG_dash_ground_no_dir", "REG", _spec_run.bind({"ticks": 90,
		"events": [[5, "press", "dash"], [6, "release", "dash"]]}))
	await _scenario("REG_dash_ground_with_dir", "REG", _spec_run.bind({"ticks": 90,
		"events": [[3, "press", "move_right"], [5, "press", "dash"], [6, "release", "dash"]]}))
	await _scenario("REG_dash_to_jump", "REG", _spec_run.bind({"ticks": 90,
		"events": [[5, "press", "dash"], [6, "release", "dash"], [12, "press", "jump"], [14, "release", "jump"]]}))
	# Dash.gd:47 tem uma chamada a AirDash, mas AirDash é um State INDEPENDENTE (dash aéreo da
	# armadura). Este cenário só alcança esse ramo FORÇANDO o Dash para fora do chão (teleporte).
	await _scenario("REG_dash_branch_to_airdash_forced", "REG", _spec_run.bind({"ticks": 90,
		"events": [[5, "press", "dash"], [6, "release", "dash"],
			[10, "do", func(h: FakePlayer) -> void: h.global_position.y -= 40.0],
			[12, "press", "dash"], [13, "release", "dash"]]}))

	# Achado 9 (Dash.gd:47 sem return): só tem efeito se o dash_timer zerar no MESMO frame em que o
	# AirDash é acionado. Hoje o Dash.update continua e troca o AirDash por Fall na hora; com o
	# return, o AirDash permanece. É o cenário que torna o conserto observável.
	await _scenario("REG_dash_branch_airdash_same_frame_timer_end", "REG", _spec_run.bind({"ticks": 60,
		"events": [[5, "press", "dash"], [6, "release", "dash"],
			[8, "do", func(h: FakePlayer) -> void: h.global_position.y -= 40.0],   # is_on_floor() só muda no próximo move_and_slide
			[9, "press", "dash"],                                                  # o input injetado no tick N é visto pelo Player no passo N+1
			[10, "do", func(h: FakePlayer) -> void: h.state_machine.states["Dash"].dash_timer = 0.0],
			[10, "release", "dash"]]}))

	# -- AirDash: as ENTRADAS REAIS (Jump.gd:39, Fall.gd:68) e o que acontece ao terminar --------
	await _scenario("REG_airdash_from_jump", "REG", _spec_run.bind({"ticks": 100,
		"events": [[5, "press", "jump"], [8, "release", "jump"], [15, "press", "dash"], [16, "release", "dash"]]}))
	await _scenario("REG_airdash_from_fall", "REG", _spec_run.bind({"start": "Fall", "height": 90.0, "ticks": 100,
		"events": [[5, "press", "dash"], [6, "release", "dash"]]}))
	# Direção contrária durante e depois do AirDash: congela o comportamento ATUAL (sem freio de
	# momentum). A política de freio é decisão futura: vai aparecer aqui como diff declarado.
	await _scenario("REG_airdash_opposite_input", "REG", _spec_run.bind({"ticks": 110,
		"events": [[5, "press", "jump"], [8, "release", "jump"], [15, "press", "dash"], [16, "release", "dash"],
			[22, "press", "move_left"], [90, "release", "move_left"]]}))

	# -- Hover (X com double jump) -------------------------------------------------------
	await _scenario("REG_hover_double_jump", "REG", _spec_run.bind({"armor": {"double_jump": true}, "ticks": 160,
		"setup": func(h: FakePlayer) -> void: h.can_double_jump = true,   # (o Land.enter é quem habilita no jogo)
		"events": [[5, "press", "jump"], [8, "release", "jump"], [20, "press", "jump"], [70, "release", "jump"],
			[35, "press", "move_right"], [55, "release", "move_right"], [60, "press", "move_left"], [68, "release", "move_left"]]}))

	# -- Visual: quantas vezes cada State entra e quantas vezes o play_state é chamado ----
	for st in ["Idle", "Run", "Jump", "Fall", "Land", "Dash", "AirDash", "WallSlide", "WallKick", "Hover"]:
		var grounded: bool = st in ["Idle", "Run", "Dash", "Land"]
		var spec: Dictionary = {"start": st, "ticks": 6, "armor": {"double_jump": true}}
		if not grounded:
			spec["height"] = 80.0
		await _scenario("REG_enter_%s" % st, "REG", _spec_run.bind(spec))

	# -- Re-entrância: State que troca de State dentro do enter() ------------------------
	await _scenario("REG_nested_wallslide_to_wallkick", "REG", _spec_run.bind({"start": "WallSlide", "height": 80.0, "ticks": 6,
		"setup": func(_h: FakePlayer) -> void: InputManager.jump_buffer = InputManager.jump_buffer_time}))

	# -- Legado (SaberAttack/SaberUnequip) e ramo morto (SaberAttackAir fora da cena) -----
	await _scenario("REG_zero_saber_ground", "REG", _spec_run.bind({"char": "Zero", "ticks": 120,
		"events": [[5, "press", "shoot"], [6, "release", "shoot"]]}))
	await _scenario("REG_zero_air_attack_dead_branch", "REG", _spec_run.bind({"char": "Zero", "ticks": 60,
		"events": [[5, "press", "jump"], [8, "release", "jump"], [20, "press", "shoot"], [21, "release", "shoot"]]}))

	# -- Resolvedor de intenção (A5): cenários NEW, com a expectativa calculada AQUI --------
	if _resolver_available():
		await _scenario("NEW_resolver_ground_no_direction", "NEW", _resolver_case.bind("ground_no_direction", {}, "", ["Idle"], "Idle"))
		await _scenario("NEW_resolver_ground_with_direction", "NEW", _resolver_case.bind("ground_with_direction", {}, "move_right", ["Run"], "Run"))
		await _scenario("NEW_resolver_air_falling", "NEW", _resolver_case.bind("air_falling", {"height": 40.0, "vy": 50.0}, "", ["Fall"], "Fall"))
		await _scenario("NEW_resolver_air_rising", "NEW", _resolver_case.bind("air_rising", {"height": 40.0, "vy": -120.0}, "", ["Fall"], "Fall"))
		await _scenario("NEW_resolver_air_with_direction", "NEW", _resolver_case.bind("air_with_direction", {"height": 40.0, "vy": 50.0}, "move_right", ["Fall"], "Fall"))
		await _scenario("NEW_resolver_unknown_intent", "NEW", _resolver_unknown)
	else:
		print("STATES harness — nota: StateMachine.request() não existe (árvore anterior ao A5); cenários NEW do resolvedor ignorados.")

	# -- Land (22/11): sai sozinho; qualquer intenção o interrompe ----------------------
	if _land_fix_available():
		await _scenario("NEW_land_no_intention_completes_then_idle", "NEW", _land_no_intention)
		await _scenario("NEW_land_residual_speed_does_not_stick", "NEW", _land_residual_speed)
		await _scenario("NEW_land_move_intention_at_landing", "NEW", _land_intention_at_landing)
		await _scenario("NEW_land_move_intention_mid_land", "NEW", _land_mid.bind("move_intention", [[15, "press", "move_right"]], "Run", "X"))
		await _scenario("NEW_land_jump_intention_mid_land", "NEW", _land_mid.bind("jump_intention", [[15, "press", "jump"], [16, "release", "jump"]], "Jump", "X"))
		await _scenario("NEW_land_dash_intention_mid_land", "NEW", _land_mid.bind("dash_intention", [[15, "press", "dash"], [16, "release", "dash"]], "Dash", "X"))
		await _scenario("NEW_land_attack_intention_mid_land", "NEW", _land_mid.bind("attack_intention", [[15, "press", "shoot"], [16, "release", "shoot"]], "SaberAttack", "Zero"))
		await _scenario("NEW_land_safety_timeout_when_animation_never_ends", "NEW", _land_safety_timeout)
	else:
		print("STATES harness — nota: o Land desta árvore é anterior à correção (sem safety_timeout); cenários NEW do Land ignorados.")

	# -- Interface de intenção (B3, fatia 1): PlayerIntent ---------------------------------
	await _scenario("NEW_intent_default_follows_real_input", "NEW", _intent_default)
	await _scenario("NEW_intent_has_intent_covers_every_question", "NEW", _intent_has_intent)
	await _scenario("NEW_intent_resolver_scripted_run", "NEW", _intent_resolver.bind("scripted_run", 1.0, "", 0.0, ["Run"]))
	await _scenario("NEW_intent_resolver_ignores_real_input", "NEW", _intent_resolver.bind("scripted_idle_real_pressed", 0.0, "move_right", 0.0, ["Idle"]))
	await _scenario("NEW_intent_resolver_air_is_fall", "NEW", _intent_resolver.bind("scripted_air", 1.0, "", 40.0, ["Fall"]))
	await _scenario("NEW_intent_land_interrupted_by_scripted_intent", "NEW", _intent_land_scripted)
	await _scenario("NEW_intent_land_ignores_real_input_when_scripted", "NEW", _intent_land_ignores_real)

	# -- Encerramento condicional (B11): o SaberUnequip nunca é obrigatório ------------------
	if ResourceLoader.exists("res://player/states/RecoveryState.gd"):
		await _scenario("NEW_unequip_no_intent_runs_fully", "NEW", _unequip_no_intent)
		await _scenario("NEW_unequip_skipped_when_intent_at_combo_end", "NEW", _unequip_skipped)
		await _scenario("NEW_unequip_interrupted_by_move", "NEW", _unequip_interrupted.bind("move", [[45, "press", "move_right"]], "Run"))
		await _scenario("NEW_unequip_interrupted_by_jump", "NEW", _unequip_interrupted.bind("jump", [[45, "press", "jump"], [46, "release", "jump"]], "Jump"))
		await _scenario("NEW_unequip_interrupted_by_dash", "NEW", _unequip_interrupted.bind("dash", [[45, "press", "dash"], [46, "release", "dash"]], "Dash"))
		await _scenario("NEW_unequip_attack_intent_restarts_combo", "NEW", _unequip_restarts)
		await _scenario("NEW_unequip_safety_timeout", "NEW", _unequip_timeout)
	else:
		print("STATES harness — nota: esta árvore é anterior ao B11 (sem RecoveryState); cenários NEW do SaberUnequip ignorados.")

	# -- Técnicas (B12): o Raijingeki executa de verdade (animação + hitbox com DamageProfile) ----
	if ResourceLoader.exists(TECH_PATH_STATE):
		await _scenario("NEW_technique_starts_by_input", "NEW", _tech_starts)
		await _scenario("NEW_technique_hitbox_only_at_cue_frame", "NEW", _tech_cue_frame)
		await _scenario("NEW_technique_damage_matches_profile", "NEW", _tech_damage)
		await _scenario("NEW_technique_mirror_facing_right", "NEW", _tech_mirror.bind(true))
		await _scenario("NEW_technique_mirror_facing_left", "NEW", _tech_mirror.bind(false))
		await _scenario("NEW_technique_not_cancelable_by_jump_and_dash", "NEW", _tech_not_cancelable)
		await _scenario("NEW_technique_end_no_intent_returns_idle", "NEW", _tech_end_no_intent)
		await _scenario("NEW_technique_end_with_intent_same_tick", "NEW", _tech_end_with_intent)
		await _scenario("NEW_technique_hitbox_cleared_on_interrupt", "NEW", _tech_cleanup)
		await _scenario("NEW_technique_never_becomes_another", "NEW", _tech_never_another)
		await _scenario("NEW_technique_without_execution_is_harmless", "NEW", _tech_without_execution)
		await _scenario("NEW_technique_safety_timeout", "NEW", _tech_safety_timeout)
	else:
		print("STATES harness — nota: esta árvore é anterior ao B12 (sem TechniqueState); cenários NEW das técnicas ignorados.")

	# -- Resolução e contexto das técnicas (B12b) ---------------------------------------------------
	if ResourceLoader.exists(PATH_RESOLVER):
		await _scenario("NEW_resolver_matrix_and_order_independence", "NEW", _t_resolver_matrix)
		await _scenario("NEW_resolver_specificity_rules", "NEW", _t_resolver_specificity)
		await _scenario("NEW_resolver_requirements", "NEW", _t_resolver_requirements)
		await _scenario("NEW_context_states_publish_tags", "NEW", _t_states_publish_tags)
		await _scenario("NEW_context_air_jump_mark", "NEW", _t_air_jump_mark)
		await _scenario("NEW_context_idle_fires_when_idle", "NEW", _t_ctx_idle_fires)
		await _scenario("NEW_context_idle_blocked_while_running", "NEW", _t_ctx_idle_blocked_running)
		await _scenario("NEW_context_matrix_plain_special", "NEW", _t_ctx_matrix.bind(false, false))
		await _scenario("NEW_context_matrix_plain_special_reversed", "NEW", _t_ctx_matrix.bind(false, true))
		await _scenario("NEW_context_matrix_up_special", "NEW", _t_ctx_matrix.bind(true, false))
		await _scenario("NEW_context_matrix_up_special_reversed", "NEW", _t_ctx_matrix.bind(true, true))
		await _scenario("NEW_context_air_jump_first_jump", "NEW", _t_air_first_jump)
		await _scenario("NEW_context_air_jump_second_jump", "NEW", _t_air_second_jump)
		await _scenario("NEW_context_air_jump_mark_resets_on_landing", "NEW", _t_air_mark_resets)
		await _scenario("NEW_context_falling_only_in_fall", "NEW", _t_ctx_falling)
		await _scenario("NEW_context_dash_while_dashing", "NEW", _t_ctx_dash)
		await _scenario("NEW_context_dash_tag_not_in_idle", "NEW", _t_ctx_dash_not_from_idle)
		await _scenario("NEW_flag_legacy_meaning_kept", "NEW", _t_flag_legacy)
		await _scenario("CHK_audit_pools", "CHK", _audit_pools)
		await _scenario("CHK_audit_tags_and_damage", "CHK", _audit_tags_and_damage)
		await _scenario("CHK_contract_zero_techniques", "CHK", _audit_zero_contract)
	else:
		print("STATES harness — nota: esta árvore é anterior ao B12b (sem TechniqueResolver); cenários de resolução e contexto ignorados.")

	await _scenario("CHK_determinism_a", "CHK", _spec_run.bind(_spec_idle_run_idle()))
	await _scenario("CHK_determinism_b", "CHK", _spec_run.bind(_spec_idle_run_idle()))
	await _scenario("CHK_harness", "CHK", _chk_harness)


## O resolvedor existe nesta árvore? (permite rodar o mesmo harness em árvores anteriores ao A5)
func _resolver_available() -> bool:
	var m := StateMachine.new()
	var ok: bool = m.has_method("request")
	m.free()
	return ok


## Um contexto do resolvedor. Confere (1) QUEM responde à intenção, em conjunto: tem que ser exatamente
## o esperado (exclusividade; o Jump nunca entra) e (2) para onde a troca vai.
## O pedido é feito no tick 1, antes de qualquer update de State, para o contexto não mudar sozinho.
func _resolver_case(case_id: String, extra: Dictionary, press: String, expect_answering: Array, expect_state: String) -> void:
	var out: Dictionary = {}
	var events: Array = []
	if press != "":
		events.append([1, "press", press])
	events.append([1, "do", func(h: FakePlayer) -> void:
		h.velocity.y = float(extra.get("vy", 0.0))
		var sm: StateMachine = h.state_machine
		var answering: Array = []
		for n in sm.states:
			if sm.states[n].can_resolve(Intents.RESUME_MOVEMENT):
				answering.append(String(n))
		answering.sort()
		out["answering"] = answering
		out["ret"] = sm.request(Intents.RESUME_MOVEMENT)
		out["state"] = sm.current_state_name])
	var spec: Dictionary = {"start": "Land", "ticks": 3, "events": events}
	if extra.has("height"):
		spec["height"] = extra["height"]
	await _sim(spec)
	_expect("NEW_resolver/%s/who_answers" % case_id, out.get("answering", []) == expect_answering,
		"obtido=%s esperado=%s" % [str(out.get("answering")), str(expect_answering)])
	_expect("NEW_resolver/%s/never_jump" % case_id, not (out.get("answering", []) as Array).has("Jump"))
	_expect("NEW_resolver/%s/resolved_to" % case_id, bool(out.get("ret", false)) and String(out.get("state", "")) == expect_state,
		"ret=%s estado=%s esperado=%s" % [str(out.get("ret")), str(out.get("state")), expect_state])


## Intenção que ninguém atende: não troca de State e devolve false.
func _resolver_unknown() -> void:
	var out: Dictionary = {}
	await _sim({"start": "Land", "ticks": 3, "events": [[1, "do", func(h: FakePlayer) -> void:
		out["before"] = h.state_machine.current_state_name
		out["ret"] = h.state_machine.request(&"nao_existe")
		out["after"] = h.state_machine.current_state_name]]})
	_expect("NEW_resolver/unknown_intent/returns_false", out.get("ret", true) == false)
	_expect("NEW_resolver/unknown_intent/state_unchanged", out.has("before") and out.get("before") == out.get("after"),
		"antes=%s depois=%s" % [str(out.get("before")), str(out.get("after"))])


# -- Land: medidas na linha do tempo -----------------------------------------------------
func _tl_has(state: String) -> bool:
	for e in _tl:
		if e[1] == state:
			return true
	return false


## Quantos ticks o cenário ficou NA primeira ocorrência de `state` (até a próxima mudança).
func _tl_ticks_in(state: String) -> int:
	for i in _tl.size():
		if _tl[i][1] == state:
			var end_tick: int = int(_tl[i + 1][0]) if i + 1 < _tl.size() else _tl_end
			return end_tick - int(_tl[i][0])
	return 0


func _tl_final() -> String:
	return String(_tl[_tl.size() - 1][1]) if not _tl.is_empty() else ""


## Sem nenhuma intenção: a animação de aterrissagem toca inteira e o Land passa o controle sozinho.
func _land_no_intention() -> void:
	await _sim({"height": 60.0, "start": "Fall", "ticks": 120})
	var land: int = _tl_ticks_in("Land")
	_expect("NEW_land/no_intention/animation_plays_fully", land >= ANIM_TICKS - 4 and land <= ANIM_TICKS + 6, "Land durou %d ticks (animação=%d)" % [land, ANIM_TICKS])
	_expect("NEW_land/no_intention/exits_by_itself_to_idle", _tl_final() == "Idle", "estado final=%s" % _tl_final())


## O defeito antigo: sobra velocidade horizontal, sem direção, e o Land nunca saía.
func _land_residual_speed() -> void:
	await _sim({"start": "Land", "ticks": 120, "setup": func(h: FakePlayer) -> void: h.velocity.x = 40.0})
	_expect("NEW_land/residual_speed/does_not_stick", _tl_final() == "Idle", "estado final=%s" % _tl_final())
	_expect("NEW_land/residual_speed/leaves_after_animation", _tl_ticks_in("Land") <= ANIM_TICKS + 6, "Land durou %d ticks" % _tl_ticks_in("Land"))


## Intenção de andar já na aterrissagem: Fall -> Run, com o Land praticamente ignorado.
func _land_intention_at_landing() -> void:
	await _sim({"height": 60.0, "start": "Fall", "ticks": 60, "events": [[1, "press", "move_right"]]})
	_expect("NEW_land/intention_at_landing/reaches_run", _tl_has("Run"))
	_expect("NEW_land/intention_at_landing/land_is_ignored", _tl_ticks_in("Land") <= 2, "Land durou %d ticks" % _tl_ticks_in("Land"))


## Intenção que aparece NO MEIO do Land: ele é interrompido e o estado compatível assume já.
func _land_mid(case_id: String, events: Array, expect_state: String, char_id: String) -> void:
	await _sim({"char": char_id, "start": "Land", "ticks": 60, "events": events})
	_expect("NEW_land/%s/reaches_%s" % [case_id, expect_state], _tl_has(expect_state), "estados vistos=%s" % str(_tl))
	_expect("NEW_land/%s/land_is_interrupted" % case_id, _tl_ticks_in("Land") <= 19, "Land durou %d ticks (a intenção veio no tick 15)" % _tl_ticks_in("Land"))


## Trava de segurança: animação que nunca termina (em loop) não prende o Land.
func _land_safety_timeout() -> void:
	await _sim({"start": "Land", "ticks": 150, "setup": func(h: FakePlayer) -> void:
		h.sprite.sprite_frames.set_animation_loop("land", true)
		h.sprite.sprite_frames.set_animation_loop("jumptoidle", true)})
	var land: int = _tl_ticks_in("Land")
	var limit: int = int(1.0 * Engine.physics_ticks_per_second)
	_expect("NEW_land/safety_timeout/leaves_at_limit", land >= limit - 3 and land <= limit + 6, "Land durou %d ticks (limite=%d)" % [land, limit])
	_expect("NEW_land/safety_timeout/ends_in_idle", _tl_final() == "Idle", "estado final=%s" % _tl_final())


## O Land desta árvore já tem a correção (saída automática)? Permite rodar o harness em árvores anteriores a ela.
func _land_fix_available() -> bool:
	var n: Node = (load("res://player/states/Land.gd") as GDScript).new()
	var ok: bool = "safety_timeout" in n
	n.free()
	return ok


## A fonte padrão da intenção segue o Input real (direção e ação recém-pressionada).
func _intent_default() -> void:
	var out: Dictionary = {}
	await _sim({"ticks": 8, "events": [
		[2, "press", "move_right"],
		[2, "do", func(h: FakePlayer) -> void:
			out["dir_pressed"] = h.intent.move_direction()
			out["has_pressed"] = h.intent.has_intent()],
		[4, "release", "move_right"],
		[4, "do", func(h: FakePlayer) -> void:
			out["dir_released"] = h.intent.move_direction()
			out["has_released"] = h.intent.has_intent()],
		[6, "press", "jump"],
		[7, "do", func(h: FakePlayer) -> void: out["wants_jump"] = h.intent.wants_jump()],   # o just_pressed injetado no tick 6 é visto no 7
		[8, "release", "jump"]]})
	_expect("NEW_intent/default/direction_follows_input", is_equal_approx(float(out.get("dir_pressed", 9.0)), 1.0) and bool(out.get("has_pressed", false)), str(out))
	_expect("NEW_intent/default/released_means_no_intent", is_equal_approx(float(out.get("dir_released", 9.0)), 0.0) and not bool(out.get("has_released", true)), str(out))
	_expect("NEW_intent/default/wants_jump_on_press", bool(out.get("wants_jump", false)), str(out))


## has_intent() é derivada das perguntas: cada uma, sozinha, conta; nenhuma, não conta.
func _intent_has_intent() -> void:
	_expect("NEW_intent/has_intent/none_means_false", not ScriptedIntent.new().has_intent())
	for q in ["direction", "jump", "dash", "attack", "special"]:
		var t := ScriptedIntent.new()
		if q == "direction":
			t.direction = -1.0
		else:
			t.set(q, true)
		_expect("NEW_intent/has_intent/%s_counts" % q, t.has_intent())


## O resolvedor lê a INTERFACE, não o InputManager: com intenção roteirizada, quem responde é o que a
## intenção diz, mesmo com o teclado real dizendo outra coisa.
func _intent_resolver(case_id: String, direction: float, press_real: String, height: float, expect_answering: Array) -> void:
	var out: Dictionary = {}
	var events: Array = []
	if press_real != "":
		events.append([1, "press", press_real])
	events.append([1, "do", func(h: FakePlayer) -> void:
		var answering: Array = []
		for n in h.state_machine.states:
			if h.state_machine.states[n].can_resolve(Intents.RESUME_MOVEMENT):
				answering.append(String(n))
		answering.sort()
		out["answering"] = answering])
	var spec: Dictionary = {"start": "Land", "ticks": 3, "events": events, "setup": func(h: FakePlayer) -> void:
		var si := ScriptedIntent.new()
		si.direction = direction
		h.intent = si}
	if height > 0.0:
		spec["height"] = height
	await _sim(spec)
	_expect("NEW_intent/resolver/%s/who_answers" % case_id, out.get("answering", []) == expect_answering,
		"obtido=%s esperado=%s" % [str(out.get("answering")), str(expect_answering)])


## O Land é interrompido por uma intenção que vem da interface, sem nenhum Input real.
func _intent_land_scripted() -> void:
	await _sim({"start": "Land", "ticks": 40,
		"setup": func(h: FakePlayer) -> void: h.intent = ScriptedIntent.new(),
		"events": [[15, "do", func(h: FakePlayer) -> void: (h.intent as ScriptedIntent).jump = true],
			[16, "do", func(h: FakePlayer) -> void: (h.intent as ScriptedIntent).jump = false]]})
	_expect("NEW_intent/land_scripted/interrupts_land", _tl_ticks_in("Land") <= 19, "Land durou %d ticks (a intenção veio no tick 15)" % _tl_ticks_in("Land"))
	_expect("NEW_intent/land_scripted/ends_outside_land", _tl_final() != "Land", "estado final=%s" % _tl_final())


## E o contrário: com a fonte roteirizada, o Input REAL não interrompe o Land (ele lê a interface).
func _intent_land_ignores_real() -> void:
	await _sim({"start": "Land", "ticks": 60,
		"setup": func(h: FakePlayer) -> void: h.intent = ScriptedIntent.new(),
		"events": [[15, "press", "jump"], [16, "release", "jump"]]})
	_expect("NEW_intent/land_ignores_real/animation_plays_fully", _tl_ticks_in("Land") >= ANIM_TICKS - 4, "Land durou %d ticks" % _tl_ticks_in("Land"))


## Quantas vezes o cenário ENTROU em `state` (linha do tempo observada).
func _tl_count(state: String) -> int:
	var n: int = 0
	for e in _tl:
		if e[1] == state:
			n += 1
	return n


## Zero ataca no tick 5 (SaberAttack ~6, fim do combo ~36, SaberUnequip ~37 a ~67 no modelo do harness).
func _zero_attack_events(extra: Array) -> Array:
	var ev: Array = [[5, "press", "shoot"], [6, "release", "shoot"]]
	ev.append_array(extra)
	return ev


## Sem nenhuma intenção, o combo termina e a recuperação (SaberUnequip) toca inteira e passa o controle.
func _unequip_no_intent() -> void:
	await _sim({"char": "Zero", "ticks": 110, "events": _zero_attack_events([])})
	_expect("NEW_unequip/no_intent/attack_then_unequip", _tl_has("SaberAttack") and _tl_has("SaberUnequip"), str(_tl))
	_expect("NEW_unequip/no_intent/animation_plays_fully", _tl_ticks_in("SaberUnequip") >= ANIM_TICKS - 4 and _tl_ticks_in("SaberUnequip") <= ANIM_TICKS + 8, "SaberUnequip durou %d ticks" % _tl_ticks_in("SaberUnequip"))
	_expect("NEW_unequip/no_intent/ends_in_idle", _tl_final() == "Idle", "estado final=%s" % _tl_final())


## Com intenção NO FIM do combo (direção mantida), o SaberUnequip é ignorado por completo.
func _unequip_skipped() -> void:
	await _sim({"char": "Zero", "ticks": 90, "events": _zero_attack_events([[20, "press", "move_right"]])})
	_expect("NEW_unequip/skipped/never_enters_unequip", not _tl_has("SaberUnequip"), str(_tl))
	_expect("NEW_unequip/skipped/reaches_run", _tl_has("Run"), str(_tl))


## Intenção DURANTE o SaberUnequip: ele é interrompido e o estado compatível assume já.
func _unequip_interrupted(case_id: String, extra: Array, expect_state: String) -> void:
	await _sim({"char": "Zero", "ticks": 90, "events": _zero_attack_events(extra)})
	_expect("NEW_unequip/%s/unequip_started_first" % case_id, _tl_has("SaberUnequip"), str(_tl))
	_expect("NEW_unequip/%s/is_interrupted" % case_id, _tl_ticks_in("SaberUnequip") <= 14, "SaberUnequip durou %d ticks (a intenção veio no tick 45)" % _tl_ticks_in("SaberUnequip"))
	_expect("NEW_unequip/%s/reaches_%s" % [case_id, expect_state], _tl_has(expect_state), str(_tl))


## Um ataque durante a recuperação é uma intenção como as outras: o contexto assume e o ataque recomeça.
func _unequip_restarts() -> void:
	await _sim({"char": "Zero", "ticks": 100, "events": _zero_attack_events([[45, "press", "shoot"], [46, "release", "shoot"]])})
	_expect("NEW_unequip/attack_restarts/second_attack", _tl_count("SaberAttack") >= 2, str(_tl))
	_expect("NEW_unequip/attack_restarts/unequip_interrupted", _tl_ticks_in("SaberUnequip") <= 14, "SaberUnequip durou %d ticks" % _tl_ticks_in("SaberUnequip"))


## Trava de segurança: animação de recuperação em loop não prende o jogador.
func _unequip_timeout() -> void:
	await _sim({"char": "Zero", "ticks": 150, "events": _zero_attack_events([]),
		"setup": func(h: FakePlayer) -> void: h.sprite.sprite_frames.set_animation_loop("unequip", true)})
	var limit: int = int(1.0 * Engine.physics_ticks_per_second)
	_expect("NEW_unequip/safety_timeout/leaves_at_limit", _tl_ticks_in("SaberUnequip") >= limit - 3 and _tl_ticks_in("SaberUnequip") <= limit + 6, "SaberUnequip durou %d ticks (limite=%d)" % [_tl_ticks_in("SaberUnequip"), limit])
	_expect("NEW_unequip/safety_timeout/ends_in_idle", _tl_final() == "Idle", "estado final=%s" % _tl_final())


# ============================================================
# Técnicas (B12): TechniqueState + AttackExecution + HitboxCue
# ============================================================
# Dado SINTÉTICO (sem arte): a técnica A é "Cima + ataque" (state Raijingeki), a B é "Baixo + ataque"
# (state TechniqueB). A hitbox é um retângulo à frente (offset 30) que acerta a layer 8 (enemy).
# Os frames do sprite falso NÃO andam sozinhos: os cenários os movem à mão (h.sprite.frame = N).
# Os Resources novos são criados por load()/set() para o harness continuar rodando em árvores
# anteriores ao B12 (os cenários são pulados lá, ver _run_all).

const TECH_STATE_A: String = "Raijingeki"
const TECH_STATE_B: String = "TechniqueB"
const TECH_ANIM: StringName = &"technique"
const TECH_SET: String = "technique_set"
const TECH_DAMAGE: float = 12.5
const TECH_PATH_STATE: String = "res://player/states/TechniqueState.gd"
const TECH_PATH_EXEC: String = "res://player/data/skilltree/AttackExecution.gd"
const TECH_PATH_CUE: String = "res://systems/hitbox/HitboxCue.gd"
const PATH_RESOLVER: String = "res://player/TechniqueResolver.gd"
const PATH_PLAYER_CONTEXT: String = "res://player/PlayerContext.gd"
const PATH_CONTEXTS: String = "res://player/Contexts.gd"
const SPECIAL: String = "special_weapon"


## Alvo falso na layer 8 (enemy): registra o que o HitBus entrega a take_damage().
func _tech_target(pos: Vector2) -> FakeTarget:
	var b := FakeTarget.new()
	b.collision_layer = 8
	b.collision_mask = 0
	b.position = pos
	var col := CollisionShape2D.new()
	var shp := RectangleShape2D.new()
	shp.size = Vector2(16.0, 16.0)
	col.shape = shp
	b.add_child(col)
	_world.add_child(b)
	return b


## Hitbox sintética: 24x16 px, a 30 px à frente do pivô, dano e tipo conhecidos, acerta a layer 8.
func _tech_hitbox(duration: int) -> HitboxDef:
	var d := HitboxDef.new()
	d.size = Vector2(24.0, 16.0)
	d.offset = Vector2(30.0, 0.0)
	d.duration_frames = duration
	d.target_mask = 8
	var p := DamageProfile.new()
	p.damage = TECH_DAMAGE
	p.damage_type_id = &"electric"
	p.damage_tag = "electric"
	d.profile = p
	return d


## Uma técnica: input "ataque + modifiers" e, opcionalmente, a execução (animação + cues).
func _make_tech(state_name: String, modifiers: Array, cue_frames: Array, with_execution: bool = true,
		action: String = "shoot", context: Array = [], flag: String = "", flag_value: bool = true,
		any_modifier: bool = false, tech_id: String = "") -> TechniqueData:
	var data := TechniqueData.new()
	var inp := InputTechnique.new()
	inp.action = action
	inp.modifiers.assign(modifiers)
	inp.any_modifier = any_modifier
	inp.requires_flag = flag
	inp.flag_value = flag_value
	inp.target_state = state_name
	if not context.is_empty():
		var rc: Array = inp.get("required_context")   # por get(): o campo só existe a partir do B12b
		rc.assign(context)
	data.input = inp
	data.unlocked = true
	data.Tech_ID = tech_id
	if with_execution:
		var ex: Resource = (load(TECH_PATH_EXEC) as GDScript).new()
		ex.set("animation_set", TECH_SET)
		ex.set("animation_name", TECH_ANIM)
		var cues: Array = ex.get("cues")
		for f in cue_frames:
			var cue: Resource = (load(TECH_PATH_CUE) as GDScript).new()
			cue.set("start_frame", int(f))
			cue.set("hitbox", _tech_hitbox(0))   # 0 = vive até alguém limpar (exit, troca de animação)
			cues.append(cue)
		data.set("execution", ex)
	return data


## Aperta a técnica no tick `at` (modifier mantido por 3 ticks): o input do tick N vale no passo N+1.
func _tech_press(at: int, modifier: String = "move_up") -> Array:
	return [[at, "press", modifier], [at, "press", "shoot"], [at + 1, "release", "shoot"], [at + 3, "release", modifier]]


## Spec base das técnicas: Zero (saber), 80 ticks, técnica A com 1 cue no quadro 0. `extra` sobrescreve.
func _tech_spec(extra: Dictionary) -> Dictionary:
	var spec: Dictionary = {"char": "Zero", "ticks": 80, "techniques": [_make_tech(TECH_STATE_A, ["move_up"], [0])]}
	spec.merge(extra, true)
	return spec


func _find_line(fragment: String) -> String:
	for l in _groups[_sid]["lines"]:
		if String(l).contains(fragment):
			return String(l)
	return ""


func _tech_hits(out: Dictionary, key: String) -> int:
	return (out[key] as FakeTarget).received.size() if out.has(key) else -1


## A técnica começa pelo input, toca a animação da execução e o visual automático não a sobrescreve.
func _tech_starts() -> void:
	var out: Dictionary = {}
	var ev: Array = _tech_press(5)
	ev.append([12, "do", func(h: FakePlayer) -> void:
		out["state"] = h.state_machine.current_state_name
		out["anim"] = String(h.sprite.animation)])
	await _sim(_tech_spec({"events": ev}))
	_expect("NEW_technique/starts/enters_the_technique_state", _tl_has(TECH_STATE_A) and String(out.get("state", "")) == TECH_STATE_A, str(_tl))
	_expect("NEW_technique/starts/plays_the_execution_animation", String(out.get("anim", "")) == String(TECH_ANIM) and _find_line("player.change_animation_set|action=%s" % TECH_SET) != "", str(out))
	_expect("NEW_technique/starts/no_automatic_visual_over_it", _find_line("vl.play_state|name=%s" % TECH_STATE_A) == "", _find_line("vl.play_state|name=%s" % TECH_STATE_A))


## A hitbox só nasce quando o sprite chega ao quadro do cue (aqui, o quadro 2).
func _tech_cue_frame() -> void:
	var out: Dictionary = {}     # só números: vai para o transcript (um nó aí traria o instance id, que muda a cada execução)
	var tgt: Dictionary = {}
	var ev: Array = _tech_press(5)
	ev.append([12, "do", func(h: FakePlayer) -> void: out["early"] = HitboxArea.count_active(h)])
	ev.append([14, "do", func(h: FakePlayer) -> void: h.sprite.frame = 1])
	ev.append([18, "do", func(h: FakePlayer) -> void: out["frame1"] = HitboxArea.count_active(h)])
	ev.append([20, "do", func(h: FakePlayer) -> void: h.sprite.frame = 2])
	ev.append([28, "do", func(h: FakePlayer) -> void: out["frame2"] = HitboxArea.count_active(h)])
	await _sim(_tech_spec({"events": ev,
		"techniques": [_make_tech(TECH_STATE_A, ["move_up"], [2])],
		"setup": func(_h: FakePlayer) -> void: tgt["t"] = _tech_target(Vector2(30.0, 178.0))}))
	_expect("NEW_technique/cue_frame/no_hitbox_before_the_frame", int(out.get("early", -1)) == 0 and int(out.get("frame1", -1)) == 0, str(out))
	_expect("NEW_technique/cue_frame/hitbox_at_the_frame", int(out.get("frame2", -1)) == 1, str(out))
	_expect("NEW_technique/cue_frame/target_hit_once", _tech_hits(tgt, "t") == 1, "hits=%d" % _tech_hits(tgt, "t"))


## O dano que chega ao alvo é exatamente o DamageProfile da hitbox (valor, tipo e tag).
func _tech_damage() -> void:
	var out: Dictionary = {}
	await _sim(_tech_spec({"events": _tech_press(5),
		"setup": func(_h: FakePlayer) -> void: out["t"] = _tech_target(Vector2(30.0, 178.0))}))
	var t: FakeTarget = out["t"]
	_expect("NEW_technique/damage/one_hit_per_hitbox", t.received.size() == 1, "hits=%d" % t.received.size())
	if t.received.size() == 1:
		var r: Dictionary = t.received[0]
		_expect("NEW_technique/damage/matches_the_profile", is_equal_approx(float(r["value"]), TECH_DAMAGE) and r["type"] == &"electric" and r["tag"] == "electric", str(r))


## O espelhamento segue o facing do dono: o alvo do lado em que ele olha é acertado; o outro, não.
func _tech_mirror(facing_right: bool) -> void:
	var out: Dictionary = {}
	await _sim(_tech_spec({"events": _tech_press(5),
		"setup": func(h: FakePlayer) -> void:
			h.facing_right = facing_right
			out["right"] = _tech_target(Vector2(30.0, 178.0))
			out["left"] = _tech_target(Vector2(-30.0, 178.0))}))
	var side: String = "right" if facing_right else "left"
	var other: String = "left" if facing_right else "right"
	_expect("NEW_technique/mirror/%s/target_in_front_is_hit" % side, _tech_hits(out, side) == 1, "hits=%d" % _tech_hits(out, side))
	_expect("NEW_technique/mirror/%s/target_behind_is_not_hit" % side, _tech_hits(out, other) == 0, "hits=%d" % _tech_hits(out, other))


## Não cancelável: pulo e dash apertados durante a técnica não a interrompem.
func _tech_not_cancelable() -> void:
	var ev: Array = _tech_press(5)
	ev.append_array([[14, "press", "jump"], [15, "release", "jump"], [20, "press", "dash"], [21, "release", "dash"]])
	await _sim(_tech_spec({"events": ev}))
	_expect("NEW_technique/not_cancelable/jump_and_dash_do_not_interrupt", not _tl_has("Jump") and not _tl_has("Dash"), str(_tl))
	_expect("NEW_technique/not_cancelable/runs_the_whole_animation", _tl_ticks_in(TECH_STATE_A) >= ANIM_TICKS - 4, "durou %d ticks" % _tl_ticks_in(TECH_STATE_A))


## Sem intenção no fim: a técnica termina sozinha e retoma a movimentação (Idle).
func _tech_end_no_intent() -> void:
	await _sim(_tech_spec({"events": _tech_press(5)}))
	var n: int = _tl_ticks_in(TECH_STATE_A)
	_expect("NEW_technique/end_no_intent/animation_plays_fully", n >= ANIM_TICKS - 4 and n <= ANIM_TICKS + 8, "durou %d ticks" % n)
	_expect("NEW_technique/end_no_intent/returns_to_idle", _tl_final() == "Idle", str(_tl))


## Com intenção (direção mantida) a técnica NÃO é cortada nem tira o corpo do lugar; ao terminar,
## o contexto assume NO MESMO tick: o Run já aparece com a velocidade de corrida (Run.update rodou).
func _tech_end_with_intent() -> void:
	var out: Dictionary = {}
	var ev: Array = [[2, "press", "move_right"]]
	ev.append_array(_tech_press(10))
	ev.append([15, "do", func(h: FakePlayer) -> void: out["px_a"] = h.global_position.x])
	ev.append([30, "do", func(h: FakePlayer) -> void: out["px_b"] = h.global_position.x])
	await _sim(_tech_spec({"ticks": 90, "events": ev}))
	var n: int = _tl_ticks_in(TECH_STATE_A)
	_expect("NEW_technique/end_with_intent/direction_does_not_cut_it", n >= ANIM_TICKS - 4 and n <= ANIM_TICKS + 8, "durou %d ticks" % n)
	_expect("NEW_technique/end_with_intent/body_stays_put", is_equal_approx(float(out.get("px_a", -1.0)), float(out.get("px_b", -2.0))), str(out))
	_expect("NEW_technique/end_with_intent/hands_over_directly_to_run", _tl_final() == "Run" and _tl_count("Idle") == 1, str(_tl))
	var line: String = _find_line("state=Run|prev=%s" % TECH_STATE_A)
	_expect("NEW_technique/end_with_intent/same_tick_handover", line.contains("vx=180.000"), line)


## A hitbox some junto com a técnica: interrompida de fora (como um Hurt), nada fica órfão.
func _tech_cleanup() -> void:
	var out: Dictionary = {}
	var ev: Array = _tech_press(5)
	ev.append([14, "do", func(h: FakePlayer) -> void:
		out["before"] = HitboxArea.count_active(h)
		h.state_machine.change_state("Idle")
		out["after"] = HitboxArea.count_active(h)])
	ev.append([20, "do", func(h: FakePlayer) -> void:
		var kids: int = 0
		for c in h.get_children():
			if c is HitboxArea:
				kids += 1
		out["kids"] = kids])
	await _sim(_tech_spec({"events": ev}))
	_expect("NEW_technique/cleanup/hitbox_was_alive_before", int(out.get("before", -1)) == 1, str(out))
	_expect("NEW_technique/cleanup/no_hitbox_right_after_exit", int(out.get("after", -1)) == 0, str(out))
	_expect("NEW_technique/cleanup/no_node_left", int(out.get("kids", -1)) == 0, str(out))


## Uma técnica nunca vira outra: com dois States de técnica na cena, a B termina na B
## (a armadilha antiga do Idle mandava QUALQUER técnica para o Raijingeki).
func _tech_never_another() -> void:
	await _sim(_tech_spec({"events": _tech_press(5, "move_down"),
		"techniques": [_make_tech(TECH_STATE_A, ["move_up"], [0]), _make_tech(TECH_STATE_B, ["move_down"], [0])]}))
	_expect("NEW_technique/never_another/b_reaches_b", _tl_has(TECH_STATE_B), str(_tl))
	_expect("NEW_technique/never_another/a_is_never_entered", not _tl_has(TECH_STATE_A), str(_tl))


## Dado incompleto (técnica sem execution): não prende o jogador, não cria hitbox, não quebra.
func _tech_without_execution() -> void:
	var h: FakePlayer = await _sim(_tech_spec({"ticks": 40, "events": _tech_press(5),
		"techniques": [_make_tech(TECH_STATE_A, ["move_up"], [], false)]}))
	_expect("NEW_technique/no_execution/does_not_trap_the_player", _tl_has(TECH_STATE_A) and _tl_ticks_in(TECH_STATE_A) <= 3 and _tl_final() == "Idle", str(_tl))
	_expect("NEW_technique/no_execution/no_hitbox", HitboxArea.count_active(h) == 0)


## Trava de segurança: animação em loop (nunca termina) não prende o jogador.
func _tech_safety_timeout() -> void:
	await _sim(_tech_spec({"ticks": 160, "events": _tech_press(5), "tech_timeout": 1.0,
		"setup": func(h: FakePlayer) -> void: h.sprite.sprite_frames.set_animation_loop(String(TECH_ANIM), true)}))
	var limit: int = int(1.0 * Engine.physics_ticks_per_second)
	var n: int = _tl_ticks_in(TECH_STATE_A)
	_expect("NEW_technique/safety_timeout/leaves_at_limit", n >= limit - 3 and n <= limit + 6, "durou %d ticks (limite=%d)" % [n, limit])
	_expect("NEW_technique/safety_timeout/ends_in_idle", _tl_final() == "Idle", str(_tl))


# ============================================================
# Resolução e contexto das técnicas (B12b)
# ============================================================
# Parte 1: o TechniqueResolver sozinho (sem simulação), com entrada e contexto falsos.
# Parte 2: os States reais publicando contextos e o resolvedor ligado ao _check_techniques.
# Parte 3: auditoria dos DADOS REAIS do projeto (listas das armaduras e técnicas).
# Tudo é montado por load()/set() para o harness continuar rodando em árvores anteriores ao B12b.

func _mk(id: String, mods: Array, ctx: Array = [], any_modifier: bool = false, flag: String = "", flag_value: bool = true) -> TechniqueData:
	return _make_tech("S_" + id, mods, [], false, SPECIAL, ctx, flag, flag_value, any_modifier, id)


## Roda o resolvedor com entrada e contexto falsos. Devolve a técnica (ou null).
func _resolve(pool: Array, just: Array, held: Array, tags: Array, flags: Object = null) -> Variant:
	var inp := FakeInput.new()
	inp.just.assign(just)
	inp.held.assign(held)
	var resolver: GDScript = load(PATH_RESOLVER)
	var ctx_script: GDScript = load(PATH_PLAYER_CONTEXT)
	return resolver.resolve(pool, inp, ctx_script.from(tags, flags))


func _winner_id(pool: Array, held: Array, tags: Array) -> String:
	var w: Variant = _resolve(pool, [SPECIAL], held, tags)
	return String(w.Tech_ID) if w != null else ""


func _permutations(items: Array) -> Array:
	if items.size() <= 1:
		return [items.duplicate()]
	var out: Array = []
	for i in items.size():
		var rest: Array = items.duplicate()
		var head: Variant = rest.pop_at(i)
		for tail in _permutations(rest):
			out.append([head] + tail)
	return out


## Detalhe sem espaço sobrando: vazio se não há nada a listar, senão " a; b".
func _tail(items: Array) -> String:
	return "" if items.is_empty() else " " + "; ".join(items)


func _tl_tick(state: String) -> int:
	for e in _tl:
		if e[1] == state:
			return int(e[0])
	return -1


## Raijingeki (parado), Ryuenjin (Cima), Raikousen (Esq. ou Dir.) e Hyouretsuzan (Baixo, no ar).
func _matrix_pool() -> Array:
	return [
		_mk("R", [], ["idle"]),
		_mk("Y", ["move_up"], ["grounded"]),
		_mk("K", ["move_left", "move_right"], ["grounded"], true),
		_mk("H", ["move_down"], ["airborne"]),
	]


func _t_resolver_matrix() -> void:
	var cases: Array = [
		[[], ["idle", "grounded"], "R"],                       # especial parado: Raijingeki
		[["move_up"], ["idle", "grounded"], "Y"],              # especial + Cima parado: Ryuenjin
		[[], ["run", "grounded"], ""],                         # correndo: o Raijingeki exige idle
		[["move_up"], ["run", "grounded"], "Y"],
		[["move_right"], ["run", "grounded"], "K"],            # grupo OR (Esq. ou Dir.)
		[["move_down"], ["falling", "airborne"], "H"],
		[["move_up"], ["falling", "airborne"], ""],            # Cima no ar: ninguém
		[[], ["falling", "airborne"], ""],
	]
	var pool: Array = _matrix_pool()
	var wrong: Array[String] = []
	for c in cases:
		var got: String = _winner_id(pool, c[0], c[1])
		if got != c[2]:
			wrong.append("held=%s ctx=%s esperado='%s' obtido='%s'" % [str(c[0]), str(c[1]), c[2], got])
	_expect("NEW_resolver/matrix/expected_winner_per_case", wrong.is_empty(), "; ".join(wrong) if not wrong.is_empty() else "casos=%d" % cases.size())
	var perms: Array = _permutations(pool)
	var divergent: int = 0
	for perm in perms:
		for c in cases:
			if _winner_id(perm, c[0], c[1]) != c[2]:
				divergent += 1
	_expect("NEW_resolver/matrix/order_independent_in_every_permutation", divergent == 0,
		"permutações=%d casos=%d divergências=%d" % [perms.size(), cases.size(), divergent])
	_expect("NEW_resolver/matrix/nothing_when_the_action_is_not_pressed", _resolve(pool, [], [], ["idle", "grounded"]) == null)


func _t_resolver_specificity() -> void:
	(load(PATH_RESOLVER) as GDScript).reset_warnings()
	var up_only: TechniqueData = _mk("A", ["move_up"])
	var plain: TechniqueData = _mk("B", [])
	_expect("NEW_resolver/specificity/more_modifiers_wins_in_both_orders",
		_winner_id([up_only, plain], ["move_up"], []) == "A" and _winner_id([plain, up_only], ["move_up"], []) == "A")
	var and_two: TechniqueData = _mk("C", ["move_up", "move_right"])
	var or_one: TechniqueData = _mk("D", ["move_left", "move_right", "move_down"], [], true)   # 3 opções, mas o grupo conta 1
	var held: Array = ["move_up", "move_right", "move_left"]
	_expect("NEW_resolver/specificity/and_group_beats_or_group",
		_winner_id([and_two, or_one], held, []) == "C" and _winner_id([or_one, and_two], held, []) == "C")
	var grounded_up: TechniqueData = _mk("E", ["move_up"], ["grounded"])
	var idle_up: TechniqueData = _mk("F", ["move_up"], ["grounded", "idle"])
	_expect("NEW_resolver/specificity/more_context_wins_on_equal_modifiers",
		_winner_id([grounded_up, idle_up], ["move_up"], ["grounded", "idle"]) == "F"
		and _winner_id([idle_up, grounded_up], ["move_up"], ["grounded", "idle"]) == "F"
		and _winner_id([idle_up, grounded_up], ["move_up"], ["grounded", "run"]) == "E")
	var locked: TechniqueData = _mk("G", [])
	locked.unlocked = false
	_expect("NEW_resolver/specificity/locked_technique_is_ignored",
		_winner_id([locked], [], []) == "" and _winner_id([locked, plain], [], []) == "B")
	var t1: TechniqueData = _mk("T1", ["move_up"])
	var t2: TechniqueData = _mk("T2", ["move_up"])
	_expect("NEW_resolver/specificity/total_tie_is_deterministic_and_reported",
		_winner_id([t1, t2], ["move_up"], []) == "T1" and _winner_id([t2, t1], ["move_up"], []) == "T1"
		and (load(PATH_RESOLVER) as GDScript).has_warned("tie:"))


func _t_resolver_requirements() -> void:
	var resolver: GDScript = load(PATH_RESOLVER)
	resolver.reset_warnings()
	var needs_idle: TechniqueData = _mk("N", [], ["idle"])
	_expect("NEW_resolver/requirements/context_must_hold",
		_winner_id([needs_idle], [], ["idle"]) == "N" and _winner_id([needs_idle], [], ["run"]) == "")
	var typo: TechniqueData = _mk("U", [], ["idel"])
	_expect("NEW_resolver/requirements/unknown_tag_never_fires_and_warns",
		_winner_id([typo], [], ["idel"]) == "" and resolver.has_warned("tag:idel"))
	var flags := FakeFlags.new()   # can_double_jump = true
	var wants_false: TechniqueData = _mk("W", [], [], false, "can_double_jump", false)
	var wants_true: TechniqueData = _mk("V", [], [], false, "can_double_jump", true)
	var r1: Variant = _resolve([wants_false], [SPECIAL], [], [], flags)
	var r2: Variant = _resolve([wants_true], [SPECIAL], [], [], flags)
	_expect("NEW_resolver/requirements/existing_flag_keeps_its_old_meaning", r1 == null and r2 != null and r2.Tech_ID == "V")
	var missing: TechniqueData = _mk("M", [], [], false, "idle", true)
	_expect("NEW_resolver/requirements/missing_flag_never_fires_and_warns",
		_resolve([missing], [SPECIAL], [], [], flags) == null and resolver.has_warned("flag:idle"))
	_expect("NEW_resolver/requirements/no_requirement_always_holds", _winner_id([_mk("Z", [])], [], []) == "Z")


## Cada State de movimento descreve a si mesmo; os demais não publicam nada.
func _t_states_publish_tags() -> void:
	var h: FakePlayer = await _sim({"ticks": 2})
	var expected: Dictionary = {
		"Idle": ["idle", "grounded"], "Run": ["run", "grounded"], "Jump": ["jumping", "airborne"],
		"Fall": ["falling", "airborne"], "Dash": ["dash", "grounded"], "AirDash": ["air_dash", "airborne"],
		"WallSlide": ["wall_slide", "airborne"], "Land": [], "Hover": [], "WallKick": [], "SaberAttack": [],
	}
	var wrong: Array[String] = []
	for n in expected:
		var got: Array = []
		for t in h.state_machine.states[n].contexts():
			got.append(String(t))
		if got != expected[n]:
			wrong.append("%s esperado=%s obtido=%s" % [n, str(expected[n]), str(got)])
	_expect("NEW_context/states/each_state_publishes_its_own_tags", wrong.is_empty(), "; ".join(wrong) if not wrong.is_empty() else "states=%d" % expected.size())


## A marca do pulo aéreo nasce, cresce e zera num lugar só, e não é enganada por armadura sem double jump.
func _t_air_jump_mark() -> void:
	var h: FakePlayer = await _sim({"ticks": 2, "char": "Zero"})
	var ctx_script: GDScript = load(PATH_PLAYER_CONTEXT)
	var tag: StringName = &"air_jump_used"
	h.can_double_jump = false   # armadura SEM double jump: já nasce falso
	_expect("NEW_context/air_jump_mark/not_fooled_by_an_armor_without_double_jump", h.air_jumps_used == 0 and not ctx_script.of(h).has(tag))
	h.can_double_jump = true
	h.consume_air_jump()
	_expect("NEW_context/air_jump_mark/consuming_marks_the_flight", h.air_jumps_used == 1 and not h.can_double_jump and ctx_script.of(h).has(tag))
	h.restore_air_jump(true)
	_expect("NEW_context/air_jump_mark/restoring_clears_the_mark", h.air_jumps_used == 0 and h.can_double_jump and not ctx_script.of(h).has(tag))


## Aperta o botão especial no tick `at`, com um modifier opcional segurado por 3 ticks.
func _special_press(at: int, modifier: String = "") -> Array:
	var ev: Array = [[at, "press", SPECIAL], [at + 1, "release", SPECIAL]]
	if modifier != "":
		ev.append_array([[at, "press", modifier], [at + 3, "release", modifier]])
	return ev


func _ctx_tech(state_name: String, ctx: Array, mods: Array = [], id: String = "") -> TechniqueData:
	return _make_tech(state_name, mods, [0], true, SPECIAL, ctx, "", true, false, id)


func _t_ctx_idle_fires() -> void:
	await _sim(_tech_spec({"ticks": 60, "events": _special_press(5),
		"techniques": [_ctx_tech(TECH_STATE_A, ["idle"])]}))
	_expect("NEW_context/idle/fires_when_idle", _tl_has(TECH_STATE_A), str(_tl))


func _t_ctx_idle_blocked_running() -> void:
	var ev: Array = [[2, "press", "move_right"]]
	ev.append_array(_special_press(12))
	ev.append([40, "release", "move_right"])
	await _sim(_tech_spec({"ticks": 60, "events": ev, "techniques": [_ctx_tech(TECH_STATE_A, ["idle"])]}))
	_expect("NEW_context/idle/blocked_while_running", _tl_has("Run") and not _tl_has(TECH_STATE_A), str(_tl))


## O seu caso: no chão, "especial" dá Raijingeki e "especial + Cima" dá Ryuenjin, em qualquer ordem da lista.
func _t_ctx_matrix(with_up: bool, reversed: bool) -> void:
	var pool: Array = [_ctx_tech("Raijingeki", ["idle"]), _ctx_tech("Ryuenjin", ["grounded"], ["move_up"])]
	if reversed:
		pool.reverse()
	await _sim(_tech_spec({"ticks": 60, "events": _special_press(5, "move_up" if with_up else ""), "techniques": pool}))
	var want: String = "Ryuenjin" if with_up else "Raijingeki"
	var other: String = "Raijingeki" if with_up else "Ryuenjin"
	_expect("NEW_context/matrix/%s%s/the_requested_technique_runs" % ["up" if with_up else "plain", "_reversed" if reversed else ""],
		_tl_has(want) and not _tl_has(other), str(_tl))


func _air_spec(extra: Dictionary) -> Dictionary:
	var spec: Dictionary = {"char": "Zero", "ticks": 100, "armor": {"double_jump": true}, "techniques": [],
		"setup": func(h: FakePlayer) -> void: h.can_double_jump = true}   # (o Land.enter é quem habilita no jogo)
	spec.merge(extra, true)
	return spec


func _air_tech() -> TechniqueData:
	return _ctx_tech("TechAir", ["air_jump_used"])


func _t_air_first_jump() -> void:
	var ev: Array = [[5, "press", "jump"], [8, "release", "jump"]]
	ev.append_array(_special_press(14))
	await _sim(_air_spec({"events": ev, "tech_lists": {"air": [_air_tech()]}}))
	_expect("NEW_context/air_jump/first_jump_does_not_fire", _tl_has("Jump") and not _tl_has("TechAir"), str(_tl))


func _t_air_second_jump() -> void:
	var ev: Array = [[5, "press", "jump"], [8, "release", "jump"], [15, "press", "jump"], [18, "release", "jump"]]
	ev.append_array(_special_press(24))
	await _sim(_air_spec({"events": ev, "tech_lists": {"air": [_air_tech()]}}))
	_expect("NEW_context/air_jump/second_jump_fires", _tl_has("TechAir"), str(_tl))


## Depois de pousar a marca zera: um NOVO primeiro pulo não dispara a técnica do segundo.
## (A linha do tempo só registra troca de NOME de State: o segundo pulo, Jump -> Jump, não aparece nela;
## por isso a marca é medida diretamente.)
func _t_air_mark_resets() -> void:
	var out: Dictionary = {}
	var ev: Array = [[5, "press", "jump"], [8, "release", "jump"], [15, "press", "jump"], [18, "release", "jump"]]
	ev.append([30, "do", func(h: FakePlayer) -> void: out["used_in_first_flight"] = h.air_jumps_used])
	ev.append([120, "do", func(h: FakePlayer) -> void: out["after_landing"] = h.air_jumps_used])
	ev.append_array([[150, "press", "jump"], [153, "release", "jump"]])
	ev.append([158, "do", func(h: FakePlayer) -> void: out["second_flight"] = h.air_jumps_used])
	ev.append_array(_special_press(160))
	await _sim(_air_spec({"ticks": 200, "events": ev, "tech_lists": {"air": [_air_tech()]}}))
	_expect("NEW_context/air_jump/mark_is_set_in_the_flight_and_cleared_by_landing",
		int(out.get("used_in_first_flight", -1)) == 1 and int(out.get("after_landing", -1)) == 0 and int(out.get("second_flight", -1)) == 0, str(out))
	_expect("NEW_context/air_jump/new_first_jump_does_not_fire", _tl_has("Land") and _tl_has("Jump") and not _tl_has("TechAir"), str(_tl))


## "Caindo": a técnica só vale no State Fall (e o Fall passou a consultar a lista aérea).
func _t_ctx_falling() -> void:
	var ev: Array = [[5, "press", "jump"], [20, "release", "jump"]]
	ev.append_array(_special_press(12))   # subindo (Jump): não vale
	ev.append_array(_special_press(40))   # caindo (Fall): vale
	await _sim(_air_spec({"ticks": 70, "events": ev,
		"tech_lists": {"air": [_ctx_tech("TechFall", ["falling"])]}}))
	var fall_tick: int = _tl_tick("Fall")
	var tech_tick: int = _tl_tick("TechFall")
	_expect("NEW_context/falling/fires_only_while_falling", fall_tick > 0 and tech_tick > fall_tick, "Fall em %d, TechFall em %d" % [fall_tick, tech_tick])


func _t_ctx_dash() -> void:
	var ev: Array = [[5, "press", "dash"], [6, "release", "dash"]]
	ev.append_array(_special_press(12))
	await _sim(_tech_spec({"ticks": 70, "events": ev, "techniques": [],
		"tech_lists": {"dash": [_ctx_tech("TechDash", ["dash"])]}}))
	_expect("NEW_context/dash/fires_while_dashing", _tl_has("Dash") and _tl_has("TechDash"), str(_tl))


func _t_ctx_dash_not_from_idle() -> void:
	await _sim(_tech_spec({"ticks": 40, "events": _special_press(5),
		"techniques": [_ctx_tech("TechDash", ["dash"])]}))
	_expect("NEW_context/dash/tag_never_holds_in_idle", not _tl_has("TechDash"), str(_tl))


## requires_flag continua com o significado antigo (Mikazukizan: can_double_jump == false, no ar).
func _t_flag_legacy() -> void:
	var legacy: TechniqueData = _make_tech("TechFlag", [], [0], true, SPECIAL, [], "can_double_jump", false, false, "L")
	var ev: Array = [[5, "press", "jump"], [8, "release", "jump"]]
	ev.append_array(_special_press(10))   # ainda pode pular de novo (flag true): não vale
	ev.append_array([[15, "press", "jump"], [18, "release", "jump"]])
	ev.append_array(_special_press(24))   # pulo aéreo gasto (flag false): vale
	await _sim(_air_spec({"events": ev, "tech_lists": {"air": [legacy]}}))
	var fired: int = _tl_tick("TechFlag")
	_expect("NEW_flag/legacy/fires_only_after_the_air_jump_is_spent", fired > 15, "TechFlag em %d" % fired)


# ── Auditoria dos DADOS REAIS (res://player/data) ─────────────

func _scan_tres(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var entry: String = d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full: String = dir_path.path_join(entry)
			if d.current_is_dir():
				_scan_tres(full, out)
			elif entry.ends_with(".tres"):
				out.append(full)
		entry = d.get_next()
	d.list_dir_end()


func _load_all(dir_path: String, base_class: String) -> Array:
	var paths: Array[String] = []
	_scan_tres(dir_path, paths)
	paths.sort()
	var out: Array = []
	for p in paths:
		var r: Resource = load(p)
		if r != null and r.get_script() != null and (r.get_script() as Script).get_global_name() == StringName(base_class):
			out.append(r)
	return out


## Duas técnicas da MESMA lista com o mesmo pedido (ação, modifiers e requisitos) são ambíguas.
func _audit_pools() -> void:
	var resolver: GDScript = load(PATH_RESOLVER)
	var armors: Array = _load_all("res://player/data/armors", "ArmorData")
	var clashes: Array[String] = []
	var pools: int = 0
	for a in armors:
		for pool_name in ["ground_techniques", "air_techniques", "dash_techniques", "wall_techniques"]:
			var seen: Dictionary = {}
			var lst: Array = a.get(pool_name)
			if lst.is_empty():
				continue
			pools += 1
			for t in lst:
				if t == null or t.input == null or not t.unlocked:
					continue
				var sig: String = resolver.signature(t.input)
				if seen.has(sig):
					clashes.append("%s/%s: '%s' e '%s' pedem o mesmo (%s)" % [(a as Resource).resource_path.get_file(), pool_name, seen[sig], t.Tech_ID, sig])
				else:
					seen[sig] = t.Tech_ID
	_expect("CHK/audit/no_two_techniques_of_a_list_ask_the_same_thing", clashes.is_empty() and armors.size() > 0,
		"armaduras=%d listas=%d%s" % [armors.size(), pools, _tail(clashes)])


## O comportamento combinado, medido nos DADOS REAIS (normal_zero.tres): no chão, "especial" parado dá
## Raijingeki, "especial + Cima" dá Ryuenjin, correndo só o Ryuenjin responde, e o ataque básico (shoot)
## nunca é roubado por uma técnica. No ar, "especial + Baixo" dá Hyouretsuzan. Em qualquer ordem da lista.
func _winner_state(pool: Array, just: Array, held: Array, tags: Array) -> String:
	var w: Variant = _resolve(pool, just, held, tags)
	return String(w.input.target_state) if w != null else ""


func _audit_zero_contract() -> void:
	var armor: Resource = load("res://player/data/armors/normal_zero.tres")
	var ground: Array = Array(armor.get("ground_techniques"))
	var air: Array = Array(armor.get("air_techniques"))
	var idle: Array = ["idle", "grounded"]
	var run: Array = ["run", "grounded"]
	var cases: Array = [
		[[SPECIAL], [], idle, "Raijingeki"],
		[[SPECIAL], ["move_up"], idle, "Ryuenjin"],
		[[SPECIAL], [], run, ""],
		[[SPECIAL], ["move_up"], run, "Ryuenjin"],
		[["shoot"], [], idle, ""],
		[["shoot"], ["move_up"], idle, ""],
	]
	var wrong: Array[String] = []
	for order in [ground, ground.duplicate()]:
		if order != ground:
			order.reverse()
		for c in cases:
			var got: String = _winner_state(order, c[0], c[1], c[2])
			if got != c[3]:
				wrong.append("ground%s just=%s held=%s ctx=%s esperado='%s' obtido='%s'" % [
					"(invertida)" if order != ground else "", str(c[0]), str(c[1]), str(c[2]), c[3], got])
	_expect("CHK/contract/zero_ground_pool_special_rules_in_any_list_order", wrong.is_empty() and ground.size() >= 2,
		"técnicas=%d casos=%d%s" % [ground.size(), cases.size(), _tail(wrong)])
	var air_cases: Array = [
		[[SPECIAL], ["move_down"], ["jumping", "airborne"], "Hyouretsuzan"],
		[[SPECIAL], ["move_down"], ["falling", "airborne"], "Hyouretsuzan"],
		[[SPECIAL], [], ["falling", "airborne"], ""],
	]
	var air_wrong: Array[String] = []
	for c in air_cases:
		var got: String = _winner_state(air, c[0], c[1], c[2])
		if got != c[3]:
			air_wrong.append("ar just=%s held=%s ctx=%s esperado='%s' obtido='%s'" % [str(c[0]), str(c[1]), str(c[2]), c[3], got])
	_expect("CHK/contract/zero_air_pool_special_down_gives_hyouretsuzan", air_wrong.is_empty() and air.size() >= 1,
		"técnicas=%d casos=%d%s" % [air.size(), air_cases.size(), _tail(air_wrong)])


func _audit_tags_and_damage() -> void:
	var all_tags: Array = (load(PATH_CONTEXTS) as GDScript).get_script_constant_map()["ALL"]
	var types: Array = (load("res://systems/damage/DamageType.gd") as GDScript).get_script_constant_map().values()
	var techs: Array = _load_all("res://player/data/skilltree", "TechniqueData")
	var bad_tags: Array[String] = []
	var bad_types: Array[String] = []
	for t in techs:
		if t.input != null:
			for tag in t.input.required_context:
				if not all_tags.has(tag):
					bad_tags.append("%s: '%s'" % [String(t.Tech_ID), String(tag)])
		var ex: Resource = t.get("execution")
		if ex != null:
			for cue in ex.get("cues"):
				if cue != null and cue.hitbox != null and cue.hitbox.profile != null and not types.has(cue.hitbox.profile.damage_type_id):
					bad_types.append("%s: tipo '%s' não existe em DamageType" % [String(t.Tech_ID), String(cue.hitbox.profile.damage_type_id)])
	_expect("CHK/audit/every_required_context_exists_in_the_vocabulary", bad_tags.is_empty() and techs.size() > 0,
		"técnicas=%d%s" % [techs.size(), _tail(bad_tags)])
	_expect("CHK/audit/every_damage_type_exists", bad_types.is_empty(), "; ".join(bad_types) if not bad_types.is_empty() else "ok")


func _spec_idle_run_idle() -> Dictionary:
	return {"ticks": 120, "events": [[5, "press", "move_right"], [45, "release", "move_right"]]}


## Grafo ESTÁTICO: para cada script de State, os destinos de change_state("X") e quantas vezes.
## Mudar qualquer chamada nominal (migração para intenção) aparece aqui como diff esperado.
func _reg_data_graph() -> void:
	var rx := RegEx.new()
	rx.compile("change_state\\(\\s*\"([A-Za-z0-9_]+)\"\\s*\\)")
	var paths: Array[String] = []
	for f in DirAccess.get_files_at(STATES_DIR):
		if f.ends_with(".gd"):
			paths.append(STATES_DIR.path_join(f))
	paths.append(INTRO_SCRIPT)
	paths.sort()
	for path in paths:
		var counts: Dictionary = {}
		for m in rx.search_all(FileAccess.get_file_as_string(path)):
			var dest: String = m.get_string(1)
			counts[dest] = int(counts.get(dest, 0)) + 1
		var keys: Array = counts.keys()
		keys.sort()
		var parts: PackedStringArray = []
		for k in keys:
			parts.append("%s:%d" % [k, counts[k]])
		_emit("DAT|graph|src=%s|%s" % [path.get_file().get_basename(), ",".join(parts)])
	var sm := StateMachine.new()
	_emit("DAT|special_visual_states|%s" % str(sm.special_visual_states))
	sm.free()


# ============================================================
# Auto-verificação do harness
# ============================================================

func _chk_harness() -> void:
	# Cada transição abaixo tem que ter sido OBSERVADA em algum cenário, senão o baseline
	# estaria protegendo menos do que promete.
	var pairs: Array[String] = ["Idle>Run", "Run>Idle", "Fall>Land", "Land>Idle", "Land>Run", "Idle>Jump", "Jump>Fall",
			"Idle>Dash", "Dash>Idle", "Dash>Run", "Dash>Jump", "Jump>AirDash", "Fall>AirDash", "AirDash>Fall",
			"Dash>AirDash", "Jump>Hover", "Idle>SaberAttack"]
	if ResourceLoader.exists(TECH_PATH_STATE):
		pairs.append_array(["Idle>Raijingeki", "Raijingeki>Idle", "Run>Raijingeki", "Raijingeki>Run", "Idle>TechniqueB"])
	for pair in pairs:
		_expect("CHK/transition_observed/%s" % pair, _seen.has(pair))

	# Mesmo cenário duas vezes tem que dar transcript idêntico (sem sorteio nem relógio).
	var a: Array = _only_trace(_groups["CHK_determinism_a"]["lines"])
	var b: Array = _only_trace(_groups["CHK_determinism_b"]["lines"])
	_expect("CHK/determinism_same_scenario_twice", not a.is_empty() and a == b,
		"linhas=%d/%d" % [a.size(), b.size()])

	var empty_groups: Array[String] = []
	for sid in _order:
		if String(_groups[sid]["tag"]) == "REG" and _only_trace(_groups[sid]["lines"]).is_empty():
			empty_groups.append(sid)
	_expect("CHK/every_reg_group_has_trace_lines", empty_groups.is_empty(),
		"grupos vazios: %s" % str(empty_groups) if not empty_groups.is_empty() else "grupos=%d" % _order.size())

	var parsed: Dictionary = _parse_groups("\n".join(_lines) + "\n")
	var mismatch: Array[String] = []
	for sid in _order:
		if String(_groups[sid]["tag"]) != "REG":
			continue
		if not parsed.has(sid) or _only_trace(parsed[sid]) != _only_trace(_groups[sid]["lines"]):
			mismatch.append(sid)
	_expect("CHK/parse_roundtrip_matches_memory", mismatch.is_empty(),
		"divergem: %s" % str(mismatch) if not mismatch.is_empty() else "ok")


# ============================================================
# Saída e comparação com o baseline
# ============================================================

func _finish() -> void:
	var path := "user://states_%s.txt" % label
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines) + "\n")
		f.close()
	print("")
	print("STATES harness [%s]" % label)
	print("STATES harness — log: %s" % ProjectSettings.globalize_path(path))
	print("STATES harness — cenários=%d" % _order.size())
	print("STATES harness — ASSERT: PASS=%d FAIL=%d" % [_pass, _fail])
	if _input_flips > 0:
		print("STATES harness — nota: o modo de input foi derrubado de fora %d vez(es) durante a execução (boot do GameManager); o harness o reafirmou, então o resultado não é afetado." % _input_flips)
	if label != BASELINE_LABEL:
		_compare_with_baseline()
	if _focus_lost > 0:
		print("STATES harness — AVISO: a janela perdeu o foco %d vez(es) durante a execução." % _focus_lost)
	if not _drift.is_empty():
		print("STATES harness — AVISO: a ENTRADA foi alterada DE FORA do harness (teclado, mouse, controle ou troca de foco) em %d ponto(s):" % _drift.size())
		for d in _drift:
			print("    - %s" % d)
	# Uma linha só, que considera TUDO: interferência, asserts (CHK e NEW) e comparação com o baseline.
	if not _drift.is_empty():
		print("STATES harness — RESULTADO GERAL: INVÁLIDO — entrada externa interferiu; os números acima NÃO valem. Rode de novo sem tocar no teclado, mouse ou controle e sem trocar de janela.")
	elif _baseline_missing:
		print("STATES harness — RESULTADO GERAL: FALHOU — sem states_baseline.txt a comparação de regressão NÃO foi feita (o OK seria falso). Copie o baseline para a pasta do user:// e rode de novo.")
	elif _fail == 0 and _regressions == 0:
		print("STATES harness — RESULTADO GERAL: OK")
	else:
		print("STATES harness — RESULTADO GERAL: FALHOU (asserts que falharam: %d | regressões: %d)" % [_fail, _regressions])


## Compara com o baseline, separando MUDANÇA DECLARADA de REGRESSÃO.
## Um lote que muda comportamento de propósito traz um arquivo de "esperado" ao lado do harness:
##   res://_states_validation/states_<label>_esperado.txt   (transcript completo do lote, já revisado)
## Para cada cenário [REG] o resultado permitido é: o esperado do lote, se ele existir; senão o baseline.
##   igual ao baseline ................ idêntico (nada mudou)
##   diferente do baseline, igual ao esperado .... mudança DECLARADA (revisada antes)
##   qualquer outra coisa ............. REGRESSÃO: mudança que ninguém declarou
## Sem arquivo de esperado, toda mudança é regressão.
func _compare_with_baseline() -> void:
	var bpath := "user://states_%s.txt" % BASELINE_LABEL
	if not FileAccess.file_exists(bpath):
		print("STATES harness — sem baseline em %s (rode primeiro com label = baseline)." % ProjectSettings.globalize_path(bpath))
		_baseline_missing = true
		return
	var base := _parse_groups(FileAccess.get_file_as_string(bpath))
	# O label é o nome do LOTE (ex.: a4b), não o nome do arquivo de esperado: aceita os dois.
	var batch: String = label.trim_suffix("_esperado")
	if batch != label:
		print("STATES harness — nota: label '%s' normalizado para '%s' (o label é o nome do lote; o arquivo de esperado é states_%s_esperado.txt)." % [label, batch, batch])
	var epath := "%s/states_%s_esperado.txt" % [EXPECTED_DIR, batch]
	var has_expected: bool = FileAccess.file_exists(epath)
	var expected: Dictionary = {}
	if has_expected:
		expected = _parse_groups(FileAccess.get_file_as_string(epath))
	var identical: int = 0
	var declared: Array[String] = []
	var regressions: Array[String] = []
	for sid in _order:
		if String(_groups[sid]["tag"]) != "REG":
			continue
		if not base.has(sid):
			print("STATES harness — cenário [REG] novo, sem baseline: %s (ignorado)" % sid)
			continue
		var cur: Array = _only_trace(_groups[sid]["lines"])
		var ref: Array = _only_trace(base[sid])
		var allowed: Array = _only_trace(expected[sid]) if expected.has(sid) else ref
		if cur == allowed:
			if cur == ref:
				identical += 1
			else:
				declared.append(sid)
		else:
			regressions.append(sid)
			print("REGRESSÃO (mudança NÃO declarada) em %s:" % sid)
			_print_first_diff(allowed, cur, "esperado do lote" if expected.has(sid) else "baseline")
	for sid in base:
		if sid.begins_with("REG_") and not _groups.has(sid):
			regressions.append(sid)
			print("REGRESSÃO: cenário do baseline sumiu: %s" % sid)
	print("STATES harness — esperado do lote: %s" % (ProjectSettings.globalize_path(epath) if has_expected else "NENHUM em %s (toda mudança conta como regressão)" % ProjectSettings.globalize_path(epath)))
	_regressions = regressions.size()
	if not has_expected and not regressions.is_empty():
		print("STATES harness — DICA: o arquivo de esperado do lote NÃO foi encontrado. Se as mudanças acima são as que o lote declara, copie states_%s_esperado.txt para %s e rode de novo. (O arquivo que o harness grava em AppData NÃO serve de esperado: ele só vale depois de revisado.)" % [batch, ProjectSettings.globalize_path(EXPECTED_DIR)])
	print("STATES harness — idênticos ao baseline: %d | mudaram como DECLARADO: %d | REGRESSÕES: %d" % [identical, declared.size(), regressions.size()])
	if regressions.is_empty():
		if declared.is_empty():
			print("STATES harness — COMPARAÇÃO: diff vazio (todos os cenários [REG] idênticos ao baseline).")
		else:
			print("STATES harness — COMPARAÇÃO: OK. Só mudanças declaradas: %s" % ", ".join(declared))
	else:
		print("STATES harness — COMPARAÇÃO: %d REGRESSÃO(ÕES) — mudança(s) que o lote não declarou." % regressions.size())


## `ref_label` diz de onde vem o lado esquerdo: "esperado do lote" (arquivo de esperado) ou "baseline".
func _print_first_diff(ref: Array, cur: Array, ref_label: String = "baseline") -> void:
	var n: int = maxi(ref.size(), cur.size())
	for i in n:
		var a: String = ref[i] if i < ref.size() else "<fim>"
		var b: String = cur[i] if i < cur.size() else "<fim>"
		if a != b:
			print("  linha %d" % (i + 1))
			print("  %s: %s" % [ref_label.rpad(17), a])
			print("  %s: %s" % ["atual".rpad(17), b])
			return


func _only_trace(lines: Array) -> Array:
	var out: Array = []
	for l in lines:
		for p in TRACE_PREFIXES:
			if l.begins_with(p):
				out.append(l)
				break
	return out


func _parse_groups(text: String) -> Dictionary:
	var res := {}
	var cur := ""
	for l in text.split("\n"):
		if l.begins_with("=== "):
			cur = l.substr(4).split(" [")[0]
			res[cur] = []
		elif cur != "" and l != "":
			var arr: Array = res[cur]
			arr.append(l)
	return res
