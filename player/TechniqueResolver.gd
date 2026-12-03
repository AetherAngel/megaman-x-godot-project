# player/TechniqueResolver.gd
class_name TechniqueResolver
extends RefCounted
## Decide QUAL técnica o jogador está pedindo, entre as candidatas de uma lista. É lógica pura:
## não conhece State nem Player, só o que recebe. Três passos, nesta ordem:
##
##   1. INPUT        a ação da técnica foi apertada agora e os modifiers casam;
##   2. CONTEXTO     os requisitos valem (required_context e, legado, requires_flag);
##   3. ESPECIFICIDADE  entre as que sobraram, vence a mais específica.
##
## Especificidade, em ordem: (a) mais modifiers exigidos (um grupo any_modifier conta 1);
## (b) mais requisitos de contexto. Assim "especial + Cima" vence "especial" puro sem depender da
## ordem da lista, e criar uma técnica nova nunca desliga outra (só vence quem é mais específica).
##
## Empate total (mesmos modifiers e mesmos requisitos) é ERRO DE DADOS: a auditoria do harness o
## reprova, e aqui o resultado continua determinístico (menor Tech_ID, depois menor caminho) e
## avisa uma vez. A ordem da lista só decide se o dado for igual em tudo.
##
## `input` é qualquer objeto com action_just_pressed(String) e action_held(String) (PlayerIntent).

## Avisos já emitidos (uma vez por causa, para não repetir a cada tick).
static var _warned: Dictionary = {}


static func resolve(pool: Array, input: Object, context: PlayerContext) -> TechniqueData:
	var best: TechniqueData = null
	var best_mods: int = -1
	var best_ctx: int = -1
	for data in pool:
		var tech: TechniqueData = data
		if tech == null or not tech.unlocked or tech.input == null:
			continue
		if not matches_input(tech.input, input):
			continue
		if not meets_requirements(tech.input, context):
			continue
		var mods: int = modifier_specificity(tech.input)
		var ctx: int = tech.input.required_context.size()
		if best == null or mods > best_mods or (mods == best_mods and ctx > best_ctx):
			best = tech
			best_mods = mods
			best_ctx = ctx
		elif mods == best_mods and ctx == best_ctx:
			var winner: TechniqueData = _tie_break(best, tech)
			if winner != best:
				best = winner
	return best


## Passo 1. A ação foi apertada agora e os modifiers casam (lista vazia = nenhum modifier exigido).
static func matches_input(tech: InputTechnique, input: Object) -> bool:
	if not input.action_just_pressed(tech.action):
		return false
	if tech.modifiers.is_empty():
		return true
	if tech.any_modifier:
		for mod in tech.modifiers:
			if input.action_held(mod):
				return true
		return false
	for mod in tech.modifiers:   # AND: todos precisam estar segurados
		if not input.action_held(mod):
			return false
	return true


## Passo 2. Todos os requisitos de contexto valem e a flag (se houver) confere.
static func meets_requirements(tech: InputTechnique, context: PlayerContext) -> bool:
	for tag in tech.required_context:
		if not Contexts.ALL.has(tag):
			_warn_once("tag:%s" % tag, "TechniqueResolver: required_context '%s' não existe em Contexts; a técnica nunca será executada." % tag)
			return false
		if not context.has(tag):
			return false
	if not tech.requires_flag.is_empty():
		if not context.has_flag(tech.requires_flag):
			_warn_once("flag:%s" % tech.requires_flag, "TechniqueResolver: requires_flag '%s' não existe no Player; a técnica nunca será executada." % tech.requires_flag)
			return false
		if context.get_flag(tech.requires_flag) != tech.flag_value:
			return false
	return true


## Quantos modifiers a técnica exige. Um grupo any_modifier ("qualquer um") conta como 1.
static func modifier_specificity(tech: InputTechnique) -> int:
	if tech.modifiers.is_empty():
		return 0
	return 1 if tech.any_modifier else tech.modifiers.size()


## Assinatura do pedido: duas técnicas da MESMA lista com a mesma assinatura são ambíguas.
static func signature(tech: InputTechnique) -> String:
	var mods: Array = Array(tech.modifiers)
	mods.sort()
	var ctx: Array = Array(tech.required_context)
	ctx.sort()
	return "%s|%s|any=%s|ctx=%s|flag=%s=%s" % [tech.action, ",".join(mods), str(tech.any_modifier),
		",".join(ctx), tech.requires_flag, str(tech.flag_value)]


## Já houve algum aviso cuja chave começa com `prefix`? ("tie:", "flag:", "tag:"). Útil para teste.
static func has_warned(prefix: String) -> bool:
	for key in _warned:
		if String(key).begins_with(prefix):
			return true
	return false


static func reset_warnings() -> void:
	_warned.clear()


# ── Interno ──────────────────────────────────────────────────

## Empate total: escolha determinística, independente da ordem da lista.
static func _tie_break(a: TechniqueData, b: TechniqueData) -> TechniqueData:
	var keys: Array = [_tie_key(a), _tie_key(b)]
	keys.sort()   # a chave do aviso não pode depender da ordem da lista
	_warn_once("tie:%s|%s" % keys,
		"TechniqueResolver: técnicas '%s' e '%s' são ambíguas (mesmo input e mesmo contexto); corrija o dado." % keys)
	return a if _tie_key(a) <= _tie_key(b) else b


static func _tie_key(t: TechniqueData) -> String:
	return "%s@%s" % [t.Tech_ID, t.resource_path]


static func _warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)
