# systems/hitbox/HitboxCue.gd
class_name HitboxCue
extends Resource

## UMA indicação "nasce esta hitbox neste quadro da animação". É só dado: não conhece Player,
## técnica nem ataque. Quem lê os cues (hoje o TechniqueState, no B13 também o ataque básico)
## decide QUANDO chamar HitboxArea.spawn(); aqui só se diz O QUE nasce e EM QUE QUADRO.
##
## TODO (arquitetura maior de hitbox): integrar os cues com FrameEvent, para que hitbox, FX e
## SFX do mesmo quadro sejam declarados no mesmo lugar, e não em dois sistemas paralelos.

## Quadro da ANIMAÇÃO em que a hitbox nasce (0 = no primeiro quadro). Se a animação pular
## quadros, o cue nasce no primeiro quadro igual ou maior que este (nunca é perdido).
@export_range(0, 600) var start_frame: int = 0

## A hitbox que nasce. Obrigatório: sem HitboxDef (e sem o DamageProfile dela) nada nasce.
## Lembrete: o ataque do Zero acerta a layer 4 (enemy, bit 8): configure target_mask = 8 na Def.
@export var hitbox: HitboxDef
