class_name InputTechnique extends Resource

@export var action: String = "shoot"
# modifiers com any_modifier = false → todos precisam estar pressionados (AND)
# modifiers com any_modifier = true  → qualquer um basta (OR) — ex: Raikousen
@export var modifiers: Array[String] = []
@export var any_modifier: bool = false
# CONTEXTO exigido (E lógico): tags de Contexts que precisam valer AGORA, ex.: ["idle"] ou
# ["air_jump_used"]. Vazio = sem restrição. Quem responde são os States (State.contexts()) e as marcas
# do Player. É a forma correta de dizer "só parado", "só caindo", "só depois do pulo aéreo".
@export var required_context: Array[StringName] = []
# flag opcional do player — ex: "can_double_jump" = false para Mikazukizan.
# É o nome de uma variável BOOLEANA do Player (não um State nem uma intenção). Se a variável não
# existir, a técnica nunca dispara e o TechniqueResolver avisa.
@export var requires_flag: String = ""
@export var flag_value: bool = true
@export var target_state: String = ""
