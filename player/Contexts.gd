# player/Contexts.gd
class_name Contexts
## Vocabulário de CONTEXTO: onde e como o Player está AGORA (diferente de intenção, que é o que o
## jogador QUER). Uma técnica diz em InputTechnique.required_context quais contextos exige; quem
## responde são os States (State.contexts()) e as marcas do Player (ver PlayerContext).
##
## Contexto novo = uma constante aqui + quem o publica. As técnicas continuam sendo só dado.

## Publicados pelo State atual (State.contexts()).
const IDLE: StringName = &"idle"               ## no chão, sem direção
const RUN: StringName = &"run"                 ## no chão, com direção
const JUMPING: StringName = &"jumping"         ## State Jump (subindo, incluindo o segundo pulo do Zero)
const FALLING: StringName = &"falling"         ## State Fall
const DASH: StringName = &"dash"               ## executando um Dash no chão
const AIR_DASH: StringName = &"air_dash"       ## executando um dash aéreo
const WALL_SLIDE: StringName = &"wall_slide"   ## deslizando na parede

## Grupos: qualquer State no chão / no ar.
const GROUNDED: StringName = &"grounded"
const AIRBORNE: StringName = &"airborne"

## Marcas do Player (ciclo de vida explícito, ver Player.consume_air_jump / restore_air_jump).
const AIR_JUMP_USED: StringName = &"air_jump_used"   ## o pulo aéreo já foi usado neste voo

## Tudo o que existe. A auditoria do harness reprova um required_context fora desta lista.
const ALL: Array[StringName] = [
	IDLE, RUN, JUMPING, FALLING, DASH, AIR_DASH, WALL_SLIDE, GROUNDED, AIRBORNE, AIR_JUMP_USED,
]
