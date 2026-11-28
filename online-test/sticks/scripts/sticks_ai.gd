extends RefCounted

const MAX_SEARCH_DEPTH: int = 8
const MAX_SEARCH_NODES: int = 30000
const WIN_SCORE: float = 100000.0
const SEARCH_INFINITY: float = 1000000000.0


static func choose_action(
	game_state: Dictionary,
	player: int,
	difficulty: String = "hard"
) -> Dictionary:
	var actions: Array[Dictionary] = _legal_actions(game_state, player)
	if actions.is_empty():
		return {}
	if difficulty == "easy":
		return actions[randi_range(0, actions.size() - 1)]

	var best_action: Dictionary = actions[0]
	var cache: Dictionary = {}
	var path: Dictionary = {}
	var nodes: Array[int] = [0]
	var budget_exhausted: Array[bool] = [false]
	var search_depth: int = 3 if difficulty == "medium" else MAX_SEARCH_DEPTH
	for depth in range(1, search_depth + 1):
		var depth_best_action: Dictionary = best_action
		var depth_best_score: float = -SEARCH_INFINITY
		var alpha: float = -SEARCH_INFINITY
		var depth_complete: bool = true
		for action in actions:
			var next_state: Dictionary = game_state.duplicate(true)
			if not SticksRules.apply_action(next_state, player, action).is_empty():
				continue
			var score: float = _search(
				next_state,
				player,
				depth - 1,
				alpha,
				SEARCH_INFINITY,
				nodes,
				budget_exhausted,
				cache,
				path
			)
			if budget_exhausted[0]:
				depth_complete = false
				break
			if score > depth_best_score:
				depth_best_score = score
				depth_best_action = action
			alpha = maxf(alpha, score)
		if not depth_complete:
			break
		best_action = depth_best_action
	return best_action


static func _search(
	game_state: Dictionary,
	ai_player: int,
	depth: int,
	alpha: float,
	beta: float,
	nodes: Array[int],
	budget_exhausted: Array[bool],
	cache: Dictionary,
	path: Dictionary
) -> float:
	var winner: int = int(game_state["winner"])
	if winner >= 0:
		return WIN_SCORE + depth if winner == ai_player else -WIN_SCORE - depth
	if depth <= 0:
		return _evaluate(game_state, ai_player)
	if nodes[0] >= MAX_SEARCH_NODES:
		budget_exhausted[0] = true
		return _evaluate(game_state, ai_player)
	nodes[0] += 1

	var state_key: String = _state_key(game_state)
	if path.has(state_key):
		return 0.0
	var cache_key: String = "%s:%d" % [state_key, depth]
	if cache.has(cache_key):
		return float(cache[cache_key])

	path[state_key] = true
	var maximizing: bool = int(game_state["turn"]) == ai_player
	var best_score: float = -SEARCH_INFINITY if maximizing else SEARCH_INFINITY
	var cutoff: bool = false
	var searched_action: bool = false
	for action in _legal_actions(game_state, int(game_state["turn"])):
		var next_state: Dictionary = game_state.duplicate(true)
		if not SticksRules.apply_action(next_state, int(game_state["turn"]), action).is_empty():
			continue
		searched_action = true
		var score: float = _search(
			next_state,
			ai_player,
			depth - 1,
			alpha,
			beta,
			nodes,
			budget_exhausted,
			cache,
			path
		)
		if maximizing:
			best_score = maxf(best_score, score)
			alpha = maxf(alpha, best_score)
		else:
			best_score = minf(best_score, score)
			beta = minf(beta, best_score)
		if beta <= alpha:
			cutoff = true
			break
		if budget_exhausted[0]:
			break
	path.erase(state_key)

	if not searched_action:
		best_score = _evaluate(game_state, ai_player)
	elif not cutoff and not budget_exhausted[0]:
		cache[cache_key] = best_score
	return best_score


static func _legal_actions(game_state: Dictionary, player: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if game_state.is_empty() or int(game_state["winner"]) >= 0:
		return result

	var hands: Array = game_state["hands"]
	for source in 2:
		if hands[player][source] == 0:
			continue
		for target in 2:
			if hands[1 - player][target] > 0:
				_append_if_legal(result, game_state, player, {
					"type": "hit",
					"source": source,
					"target_player": 1 - player,
					"target_hand": target,
				})
		if bool(game_state["settings"].get("self_hit", false)):
			for target in 2:
				if target != source and hands[player][target] > 0:
					_append_if_legal(result, game_state, player, {
						"type": "hit",
						"source": source,
						"target_player": player,
						"target_hand": target,
					})

	if not bool(game_state["split_used"]):
		var total: int = int(hands[player][0]) + int(hands[player][1])
		for left in range(maxi(0, total - 4), mini(4, total) + 1):
			_append_if_legal(result, game_state, player, {
				"type": "split",
				"left": left,
			})
	return result


static func _append_if_legal(
	actions: Array[Dictionary],
	game_state: Dictionary,
	player: int,
	action: Dictionary
) -> void:
	var test_state: Dictionary = game_state.duplicate(true)
	if SticksRules.apply_action(test_state, player, action).is_empty():
		actions.append(action)


static func _evaluate(game_state: Dictionary, ai_player: int) -> float:
	var hands: Array = game_state["hands"]
	var own_alive: int = 0
	var opponent_alive: int = 0
	var own_total: int = 0
	var opponent_total: int = 0
	for hand in 2:
		own_alive += int(int(hands[ai_player][hand]) > 0)
		opponent_alive += int(int(hands[1 - ai_player][hand]) > 0)
		own_total += int(hands[ai_player][hand])
		opponent_total += int(hands[1 - ai_player][hand])

	var score: float = float(own_alive - opponent_alive) * 1200.0
	score += float(own_total - opponent_total) * 12.0
	score += float(_immediate_knockouts(game_state, ai_player)) * 100.0
	score -= float(_immediate_knockouts(game_state, 1 - ai_player)) * 110.0
	if int(game_state["turn"]) == ai_player:
		score += 8.0
	else:
		score -= 8.0
	return score


static func _immediate_knockouts(game_state: Dictionary, attacker: int) -> int:
	var hands: Array = game_state["hands"]
	var count: int = 0
	for source in 2:
		var attack_value: int = int(hands[attacker][source])
		if attack_value == 0:
			continue
		for target in 2:
			var target_value: int = int(hands[1 - attacker][target])
			if target_value > 0 and _resulting_value(game_state, attack_value, target_value) == 0:
				count += 1
	return count


static func _resulting_value(game_state: Dictionary, attack_value: int, target_value: int) -> int:
	var total: int = attack_value + target_value
	if bool(game_state["settings"].get("exact_five", false)):
		return 0 if total == 5 else total % 5
	return 0 if total >= 5 else total


static func _state_key(game_state: Dictionary) -> String:
	var hands: Array = game_state["hands"]
	return "%d,%d:%d,%d:%d:%d" % [
		int(hands[0][0]),
		int(hands[0][1]),
		int(hands[1][0]),
		int(hands[1][1]),
		int(game_state["turn"]),
		int(bool(game_state["split_used"])),
	]
