# player/data/skilltree/AttackExecution.gd
class_name AttackExecution
extends Resource

## COMO um golpe se executa: qual animação toca e em que quadros nascem as hitboxes.
## É só dado, em composição: TechniqueData (e, no B13, AttackData) apontam para um
## AttackExecution em vez de cada um reimplementar "visual + hitbox".
##
## TODO (B13): o perfil de execução compartilhado ainda vai ganhar autoridade (quais políticas
## de controle o golpe suspende), "cancelável por", "termina em" e o próximo golpe por referência.

@export_group("Animation")
## Conjunto de animação a carregar (o mesmo conceito de Player.change_animation_set), ex.: "attack".
## Vazio = não troca o conjunto (usa o que já está carregado).
@export var animation_set: String = ""
## Nome da animação a tocar dentro do conjunto. Obrigatório: sem animação o golpe não executa.
@export var animation_name: StringName = &""

@export_group("Hitboxes")
## Hitboxes do golpe, cada uma com o quadro em que nasce. A ordem não importa.
@export var cues: Array[HitboxCue] = []
