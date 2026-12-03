# player/states/StateBase.gd
extends Node
class_name State

var cancel_used := false
var combo_consumed := false
var player: Player
## Perfil de colisão do corpo enquanto este state estiver ativo. Aplicado pelo
## StateMachine.change_state(): nenhum state chama nada por conta própria.
## Configure no Inspector (Dash e AirDash = DASH); o padrão é em pé.
@export var collision_stance: PlayerCharacterData.Stance = PlayerCharacterData.Stance.STAND

func enter() -> void: pass
func exit() -> void: pass
func update(_delta: float) -> void: pass

## Este State atende a `intent` NO CONTEXTO ATUAL? (ver StateMachine.request)
## Padrão: não. Só os States que se declaram resolvíveis sobrescrevem.
func can_resolve(_intent: StringName) -> bool: return false

## Quais CONTEXTOS (Contexts) este State representa AGORA? Cada State descreve a si mesmo, sem
## saber dos outros: é o que as técnicas consultam em required_context. Padrão: nenhum.
func contexts() -> Array[StringName]: return []

## Cede o controle ao contexto de movimento e deixa o novo State processar ESTE tick, para que o input
## que motivou a cessão (um pulo, um dash, um ataque) não se perca: Idle e Run só agem em just_pressed.
## Devolve true se houve troca.
func hand_over_to_movement(delta: float) -> bool:
	if player.state_machine.request(Intents.RESUME_MOVEMENT):
		player.state_machine.current_state.update(delta)
		return true
	return false


# =========================
# TECHNIQUE CHECKER
# =========================

## Recebe Array[TechniqueData] (ground/air/dash_techniques de ArmorData).
## Cada TechniqueData une o INPUT (tech.input: InputTechnique, reaproveitado
## dos .tres existentes) com o OUTCOME (damage_units, damage_type_id) —
## aqui só nos importa o input para decidir a transição de estado.
##
## Técnicas com unlocked = false são ignoradas — o jogador precisa
## obtê-las (progressão) antes de conseguir executá-las.
## Procura, entre as técnicas da lista, a que o jogador está pedindo AGORA e a executa.
## Quem escolhe é o TechniqueResolver (input, contexto e especificidade): a ordem da lista não decide.
func _check_techniques(techniques: Array[TechniqueData]) -> bool:
	if techniques.is_empty():
		return false
	var winner: TechniqueData = TechniqueResolver.resolve(techniques, player.intent, PlayerContext.of(player))
	if winner == null:
		return false
	player.state_machine.change_state(winner.input.target_state)
	return true
