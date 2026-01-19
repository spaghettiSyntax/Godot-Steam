extends Node


enum GamePhase { LOBBY, QUESTION, RESULTS }


signal phase_changed(new_phase)
signal player_list_updated
signal question_received(q_text, answers)


const PLAYER_COLORS = [
	Color("FF5D5D"), # Red
	Color("5DFF89"), # Green
	Color("5D9BFF"), # Blue
	Color("FFD95D"), # Yellow
	Color("FF5DFF"), # Pink
	Color("5DFFFF"), # Cyan
	Color("FF9B5D"), # Orange
	Color("B65DFF")  # Purple
]

var current_phase: GamePhase = GamePhase.LOBBY:
	set(value):
		current_phase = value
		phase_changed.emit(current_phase)
		print("Phase changed to: ", GamePhase.keys()[current_phase])
var players = {}
var current_question_index = 0
var question_db = [
	{
		"text": "What engine is this?",
		"answers": ["Unity", "Unreal", "Godot", "GameMaker"],
		"correct": 2 # Index of Godot
	},
	{
		"text": "Which RPC mode means Server only?",
		"answers": ["reliable", "any_peer", "call_local", "authority"],
		"correct": 3 # Index of authority
	}
]
var scores = {} # Format: { peer_id: score }
var players_answered = []
var round_selections = {} # Format: { peer_id: selected_index }


func _ready():
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


#region RPCS

# The RPC (Remote Procedure Call)
# @rpc("authority") = Only the server can run this command
# "any_peer" = Sent to all connected peers
# "call_local" = Run it my machine too
# "reliable" = Make sure it arrives

# I join and tell the server who I am
@rpc("any_peer", "call_local", "reliable")
func register_player(new_player_info):
	var sender_id = multiplayer.get_remote_sender_id()
	
	# If I am the server, I process the registration
	if multiplayer.is_server():
		var info_with_color = new_player_info
		
		# Assign color logic if not already there
		if not players.has(sender_id):
			var color_index = players.size() % PLAYER_COLORS.size()
			info_with_color["color"] = PLAYER_COLORS[color_index]
			info_with_color["score"] = 0
			info_with_color["seat"] = color_index
			players[sender_id] = info_with_color
			
		# Sync this new list to EVERYONE
		sync_player_list.rpc(players)
		
# The Server tells everyone the new list
@rpc("authority", "call_local", "reliable")
func sync_player_list(updated_players):
	players = updated_players
	player_list_updated.emit() # Tell the UI to redraw


# Let everyone know the current_phase
@rpc("authority", "call_local", "reliable")
func change_phase(new_phase_id):
	current_phase = new_phase_id
	
	# If we just started the Question phase, send the data
	if current_phase == GamePhase.QUESTION:
		# Clear the previous players' answers
		players_answered.clear()
		round_selections.clear()
		
		if multiplayer.is_server():
			# Pick the next question
			var q_data = question_db[current_question_index]
			# Send it to everyone
			sync_question.rpc(q_data["text"], q_data["answers"], current_question_index)
		
	
# Make sure everyone has the right question
@rpc("authority", "call_local", "reliable")
func sync_question(q_text, answers, q_index):
	# Update local index for clients
	current_question_index = q_index
	# Emit signal so the UI can update
	question_received.emit(q_text, answers)
	
	
# "any_peer" allows CLIENTS to call this on the SERVER
@rpc("any_peer", "call_local", "reliable")
func submit_answer(selected_index):
	# Security: Only the server should process the score
	if multiplayer.is_server():
		var player_id = multiplayer.get_remote_sender_id()
		
		# Prevent duplicates if they somehow spam the button
		if player_id in players_answered:
			return
			
		# Mark the player as answered
		players_answered.append(player_id)
		round_selections[player_id] = selected_index
		
		var correct_index = question_db[current_question_index]["correct"]
		
		if selected_index == correct_index:
			NetworkManager.send_log("Player " + str(player_id) + " got it right!")
			if not scores.has(player_id):
				scores[player_id] = 0
			scores[player_id] += 1
			
		# Wait for everyone to answer
		if players_answered.size() == players.size():
			end_round()
	
	
@rpc("authority", "call_local", "reliable")
func sync_results(selections, current_scores):
	round_selections = selections
	scores = current_scores
	
#endregion


func end_round():
	# Send the results data to everyone
	sync_results.rpc(round_selections, scores)
	# Move to Results
	change_phase.rpc(GamePhase.RESULTS)


func start_game_rpc():
	# Only the host can call this
	if multiplayer.is_server():
		NetworkManager.set_lobby_lock(true) # <-- Lock the door!
		change_phase.rpc(GamePhase.QUESTION)


func _on_peer_disconnected(id):
	# Only the server handles the official list
	if multiplayer.is_server():
		if players.has(id):
			players.erase(id)
			# Sync the new, shorter list to everyone
			sync_player_list(players)
			

func reset_player_data():
	players.clear()
	players_answered.clear()
	player_list_updated.emit()
	
	
func reset_game():
	# Advance Question
	current_question_index += 1
	
	# Check if we reached the end
	if current_question_index >= question_db.size():
		# GAME OVER
		current_question_index = 0
		
		# Let's reset the scores when at the end
		scores.clear()
		
		# Remember we locked the lobby so let's unlock the door
		if multiplayer.is_server():
			NetworkManager.set_lobby_lock(false)
		change_phase.rpc(GamePhase.LOBBY)
	else:
		# NEXT ROUND
		change_phase.rpc(GamePhase.QUESTION)
