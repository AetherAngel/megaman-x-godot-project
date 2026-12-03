# player/PlayerContext.gd
class_name PlayerContext
extends RefCounted
## Retrato do contexto do Player neste instante: o conjunto de tags (Contexts) que valem agora e,
## para o requires_flag legado, o acesso às variáveis do Player. Só leitura: quem decide o que vale
## são o State atual (contexts()) e as marcas do Player; este objeto apenas os junta.
##
## Montagem: PlayerContext.of(player). Para teste, PlayerContext.from(tags, flags_source).

var _tags: Dictionary = {}      # StringName -> true
var _flags: Object = null       # de onde o requires_flag lê (o Player)


static func of(player: Node) -> PlayerContext:
	var c := PlayerContext.new()
	c._flags = player
	var sm = player.get("state_machine")
	if sm != null and sm.get("current_state") != null:
		for tag in sm.current_state.contexts():
			c._tags[tag] = true
	if int(player.get("air_jumps_used")) >= 1:
		c._tags[Contexts.AIR_JUMP_USED] = true
	return c


static func from(tags: Array, flags_source: Object = null) -> PlayerContext:
	var c := PlayerContext.new()
	c._flags = flags_source
	for tag in tags:
		c._tags[StringName(tag)] = true
	return c


func has(tag: StringName) -> bool:
	return _tags.has(tag)


## A variável existe no Player? (requires_flag com nome inexistente nunca pode valer.)
func has_flag(flag_name: String) -> bool:
	return _flags != null and flag_name in _flags


func get_flag(flag_name: String) -> Variant:
	return _flags.get(flag_name) if _flags != null else null
