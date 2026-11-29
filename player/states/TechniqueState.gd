# player/states/TechniqueState.gd
class_name TechniqueState
extends State

## Executa UMA técnica do ArmorData: assume o controle, toca a animação, faz nascer as hitboxes
## nos quadros declarados e termina cedendo ao contexto de movimento.
##
## Um nó destes por técnica, em StateMachine, com o NOME IGUAL ao input.target_state da técnica
## (é por esse nome que o _check_techniques de Idle, Run, Jump, Dash e WallSlide troca para cá).
## A resolução continua lá: este State NÃO tem can_resolve. O conteúdo (animação, quadros, dano)
## vem do Resource, nada é específico de uma técnica no código.
##
## Exclusivo e NÃO cancelável: enquanto a animação toca, nenhuma intenção (pulo, dash, ataque,
## movimento) o interrompe. Só no fim ele cede: com intenção, o contexto assume NO MESMO tick
## (o input que motivou a cessão não se perde); sem intenção, volta à movimentação do contexto.
##
## TODO (B13): a autoridade de movimento ("o que a técnica suspende") e as permissões de
## cancelamento viram dado no perfil de execução; hoje a técnica simplesmente para o corpo.
## TODO (arquitetura maior de hitbox): trocar os cues por FrameEvent (ver HitboxCue).

## A técnica executada. O nome do nó deve ser technique.input.target_state.
@export var technique: TechniqueData
## Trava de segurança, em segundos: a técnica nunca dura mais que isso, mesmo que a animação
## não termine (ex.: animação em loop). Ajuste por técnica se uma animação for mais longa.
@export_range(0.1, 10.0) var safety_timeout: float = 3.0

## O State toca a própria animação (set + nome vindos do Resource). O visual automático do
## StateMachine (VisualLibrary.play_state) não roda, para não sobrescrever a animação da técnica.
var manages_own_visuals: bool = true

var _elapsed: float = 0.0
var _animation_ok: bool = false
var _spawned: Array[int] = []   # índices dos cues que já nasceram (cada um nasce uma vez)


func enter() -> void:
	_elapsed = 0.0
	_animation_ok = false
	_spawned.clear()

	# Assume o controle. TODO (B13): isto vira "autoridade" declarada em dado.
	player.stop_all_movement()

	var execution := _execution()
	if execution == null:
		push_warning("TechniqueState '%s': técnica sem 'execution'; nada a executar." % name)
		return

	if not execution.animation_set.is_empty():
		player.change_animation_set(execution.animation_set)

	var frames: SpriteFrames = player.sprite.sprite_frames
	if frames and frames.has_animation(execution.animation_name):
		player.sprite.play(execution.animation_name)
		_animation_ok = true
	else:
		push_warning("TechniqueState '%s': animação '%s' não existe no conjunto '%s'." % [
			name, execution.animation_name, execution.animation_set])

	if not technique.sfx_name.is_empty():
		SoundManager.play_sfx(technique.sfx_name, technique.sfx_volume, technique.sfx_pitch)


func update(delta: float) -> void:
	_elapsed += delta
	_spawn_due_cues()

	# Não cancelável: nenhuma intenção é lida enquanto a técnica não terminou.
	if not _is_finished():
		return

	# Fim: com intenção, o contexto assume já; sem intenção, retoma a movimentação.
	if player.intent.has_intent():
		hand_over_to_movement(delta)
	else:
		player.state_machine.request(Intents.RESUME_MOVEMENT)


func exit() -> void:
	# Nenhuma hitbox órfã: o que esta técnica criou some junto com ela, por qualquer saída
	# (fim normal, dano recebido, troca forçada).
	HitboxArea.clear(player, self)


func _execution() -> AttackExecution:
	return technique.execution if technique else null


## Faz nascer cada cue cujo quadro já chegou (uma vez). Compara com >= para que uma animação
## que pule quadros nunca perca um cue.
func _spawn_due_cues() -> void:
	var execution := _execution()
	if execution == null or not _animation_ok:
		return
	var frame: int = player.sprite.frame
	for i in execution.cues.size():
		if _spawned.has(i):
			continue
		var cue: HitboxCue = execution.cues[i]
		if cue == null:
			_spawned.append(i)
			continue
		if frame < cue.start_frame:
			continue
		_spawned.append(i)
		# frame_source = o sprite: "frame" da hitbox passa a ser frame de ANIMAÇÃO, e ela some
		# se a animação trocar.
		HitboxArea.spawn(cue.hitbox, player, self, player.sprite)


## A técnica terminou? A animação parou, não há animação para esperar (dado incompleto) ou a
## trava de segurança estourou.
func _is_finished() -> bool:
	return not _animation_ok or not player.sprite.is_playing() or _elapsed >= safety_timeout
