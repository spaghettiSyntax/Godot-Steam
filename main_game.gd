extends Control


# Debug
@onready var debug_label: Label = $DebugLabel


# UI
@onready var lobby_ui: ColorRect = $SplitContainer/Stage/LobbyUI
@onready var question_ui: ColorRect = $SplitContainer/Stage/QuestionUI
@onready var results_ui: ColorRect = $SplitContainer/Stage/ResultsUI
@onready var host_button: Button = $SplitContainer/Stage/LobbyUI/HostButton
@onready var disconnect_button: Button = $SplitContainer/Stage/LobbyUI/DisconnectButton
@onready var refresh_button: Button = $SplitContainer/Stage/LobbyUI/LobbyContainer/RefreshButton
@onready var player_list_container: VBoxContainer = $SplitContainer/Stage/LobbyUI/PlayerListContainer
@onready var start_game_button: Button = $SplitContainer/Stage/LobbyUI/StartGameButton
@onready var question_label: Label = $SplitContainer/Stage/QuestionUI/VBoxContainer/Label
@onready var next_round_button: Button = $SplitContainer/Stage/ResultsUI/NextRoundButton
@onready var timer_bar: ProgressBar = $SplitContainer/Stage/QuestionUI/ProgressBar
@onready var round_timer: Timer = $RoundTimer
@onready var winner_label: Label = $SplitContainer/Stage/ResultsUI/VBoxContainer/WinnerLabel
@onready var score_label: Label = $SplitContainer/Stage/ResultsUI/VBoxContainer/ScoreListLabel


# Lists and Containers
@onready var desk_grid_container: GridContainer = $SplitContainer/Desk/GridContainer
@onready var lobby_list: VBoxContainer = $SplitContainer/Stage/LobbyUI/LobbyContainer/ScrollContainer/LobbyList
@onready var lobby_container: VBoxContainer = $SplitContainer/Stage/LobbyUI/LobbyContainer
@onready var answer_buttons: Array = $SplitContainer/Desk/GridContainer.get_children()
@onready var result_buttons: Array = $SplitContainer/Stage/ResultsUI/VBoxContainer/GridContainer.get_children()


var player_row_scene = preload("res://scenes/ui/player_list_row.tscn")


func _ready():
	# Debug
	NetworkManager.log_updated.connect(_on_log_updated)
	if not NetworkManager.connected_to_steam:
		NetworkManager.send_log("Steam is NOT running! Is your Steam client open?")
	else:
		NetworkManager.send_log("Steam is running! User: " + Steam.getPersonaName())
		
	# GameManager
	GameManager.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(GameManager.current_phase)
	GameManager.player_list_updated.connect(update_lobby_list)
	GameManager.question_received.connect(_on_question_received)
	
	# NetworkManager
	NetworkManager.lobby_list_updated.connect(_on_lobby_list_updated)
	NetworkManager.connected_to_server.connect(_on_connected_to_server)
	NetworkManager.disconnected_from_server.connect(_on_disconnected_from_server)
		
	# UI
	round_timer.timeout.connect(_on_timer_timeout)
		
	# Button Connections
	host_button.pressed.connect(_on_host_button_pressed)
	refresh_button.pressed.connect(_on_refresh_button_pressed)
	disconnect_button.pressed.connect(_on_disconnect_button_pressed)
	start_game_button.pressed.connect(_on_start_game_pressed)
	for i in range(answer_buttons.size()):
		# Bind the index (0, 1, 2, 3) to the function call
		answer_buttons[i].pressed.connect(_on_answer_pressed.bind(i))
	next_round_button.pressed.connect(func(): GameManager.reset_game())
	
	multiplayer.peer_connected.connect(_on_peer_connected)


func _process(_delta):
	if !round_timer.is_stopped():
		timer_bar.max_value = round_timer.wait_time
		timer_bar.value = round_timer.time_left


func _on_phase_changed(phase):
	lobby_ui.hide()
	question_ui.hide()
	results_ui.hide()
	desk_grid_container.hide()
	
	match phase:
		GameManager.GamePhase.LOBBY:
			lobby_ui.show()
		GameManager.GamePhase.QUESTION:
			question_ui.show()
			desk_grid_container.show()
			round_timer.start(10)
		GameManager.GamePhase.RESULTS:
			results_ui.show()
			round_timer.stop()
			
			# Update the visuals
			display_results()
			
			# Make sure only the Host can see the button
			if multiplayer.is_server():
				next_round_button.show()
			else:
				next_round_button.hide()
				
			if GameManager.current_question_index + 1 >= GameManager.question_db.size():
				next_round_button.text = "RETURN TO LOBBY"
			else:
				next_round_button.text = "NEXT ROUND"
			


func _on_host_button_pressed():
	# Disable button to prevent double cliks
	host_button.disabled = true
	NetworkManager.host_game()
	
	
func _on_start_game_pressed():
	# Call the Game Manager to start the loop
	GameManager.start_game_rpc()
	
	
func _on_lobby_list_updated(lobbies):
	refresh_button.disabled = false
	
	# Clear old buttons
	for child in lobby_list.get_children():
		child.queue_free()
		
	# Create new buttons
	for lobby_id in lobbies:
		var lobby_name = Steam.getLobbyData(lobby_id, "name")
		var member_count = Steam.getNumLobbyMembers(lobby_id)
		var btn = Button.new()
		btn.text = str(lobby_name) + " (" + str(member_count) + " Players)"
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		
		# Connect the button to join the specific ID
		btn.pressed.connect(func(): NetworkManager.join_game(lobby_id))
		
		lobby_list.add_child(btn)
	
	
func update_lobby_list():
	# Clear old list
	for child in player_list_container.get_children():
		child.queue_free()
		
	# Rebuild from GameManager data
	for id in GameManager.players:
		var p_data = GameManager.players[id]
		var row = player_row_scene.instantiate()
		row.get_node("Label").text = p_data["name"]
		row.get_node("TextureRect").self_modulate = p_data["color"]
		player_list_container.add_child(row)
	

func _on_connected_to_server():
	# Hide the Menu, Show the "Disconnect" button
	host_button.hide()
	lobby_container.hide()
	disconnect_button.show()
	
	# Only the Server (Host) sees the Start Button
	if multiplayer.is_server():
		start_game_button.show()
	
	# Host register immediately
	if multiplayer.is_server():
		var my_name = Steam.getPersonaName()
		var my_id = multiplayer.get_unique_id()
		GameManager.register_player.rpc({ "name": my_name, "id": my_id })
	

func _on_disconnected_from_server():
	# Force the UI back to the Lobby
	lobby_ui.show()
	question_ui.hide()
	results_ui.hide()
	
	# Reset the Menu buttons
	host_button.show()
	host_button.disabled = false
	lobby_container.show()
	disconnect_button.hide()
	start_game_button.hide()
	
	# Clear local data so we don't see old players
	GameManager.reset_player_data()
	
	# Clear the list so old buttons don't linger
	for child in lobby_list.get_children():
		child.queue_free()
	
	
func _on_refresh_button_pressed():
	NetworkManager.refresh_lobby_list()
	

func _on_disconnect_button_pressed():
	# This tells the manager to close the connection and clean up
	NetworkManager.disconnect_from_server()
	
	
func _on_peer_connected(id):
	# ID 1 is the Server. If we see them connect, we are ready to talk
	if id == 1 and not multiplayer.is_server():
		# Small delay to ensure the connection pipe is fully open
		await get_tree().create_timer(0.1).timeout
		
		var my_name = Steam.getPersonaName()
		var my_id = multiplayer.get_unique_id()
		GameManager.register_player.rpc({ "name": my_name, "id": my_id })
	
	
func _on_question_received(q_text, answers):
	question_label.text = q_text
	for i in range(answer_buttons.size()):
		answer_buttons[i].text = answers[i]
		# Reset button state
		answer_buttons[i].disabled = false
		
		
func _on_answer_pressed(index):
	# Disable buttons so we can't answer twich
	for btn in answer_buttons:
		btn.disabled = true
	# Send choice to server
	GameManager.submit_answer.rpc(index)
	

func _on_timer_timeout():
	if multiplayer.is_server():
		# Force the round to end even if people haven't answered
		GameManager.end_round()
		
		
func display_results():
	# Get the Correct Answer Index
	var question_data = GameManager.question_db[GameManager.current_question_index]
	var correct_index = question_data["correct"]
	
	# Reset Buttons (Clear old avatars, reset color)
	for i in range(result_buttons.size()):
		var btn = result_buttons[i]
		btn.text = question_data["answers"][i]
		
		# Remove old avatars
		for child in btn.get_children():
			child.queue_free()
			
		# Color logic (USE SELF_MODULATE)
		if i == correct_index:
			btn.self_modulate = Color.GREEN
		else:
			btn.self_modulate = Color.RED
			
	# Place avatars
	for player_id in GameManager.round_selections:
		var answer_index = GameManager.round_selections[player_id]
		
		# Safety check (in case index is out of bounds)
		if answer_index < result_buttons.size():
			var target_btn = result_buttons[answer_index]
			create_avatar_on_button(target_btn, player_id)
			
	# Show Scores
	update_score_ui()
	
	
func create_avatar_on_button(btn, player_id):
	var p_data = GameManager.players.get(player_id)
	if !p_data:
		return
		
	var icon = TextureRect.new()
	icon.texture = player_row_scene.instantiate().get_node("TextureRect").texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(30,30)
	icon.self_modulate = p_data["color"]
	btn.add_child(icon)
	
	# Fixed Player Avatar Locations
	# Define 8 slots (2 rows of 4)
	# Adjust X/Y to your fit your button size!
	var slots = [
		Vector2(10, 10), Vector2(50, 10), Vector2(90, 10), Vector2(130, 10),
		Vector2(10, 50), Vector2(50, 50), Vector2(90, 50), Vector2(130, 50)
	]
	
	# Get the player's assigned seat (defualt to 0 if missing)
	var seat_index = p_data.get("seat", 0)
	
	# If we somehow have more than 8 players, loop back around
	if seat_index >= slots.size():
		seat_index = 0
		
	icon.position = slots[seat_index]
	
	
func update_score_ui():
	var text = "SCORES:\n"
	var highest_score = -1
	var winners = [] # List to hold all winners
	
	# Calculate Scores and Find High Score
	for id in GameManager.players:
		var p_data = GameManager.players[id]
		var score = GameManager.scores.get(id, 0)
		text += p_data["name"] + ": " + str(score) + "\n"
		
		if score > highest_score:
			highest_score = score
			winners = [p_data["name"]] # New high score, reset list
		elif score == highest_score:
			winners.append(p_data["name"]) # Tie found, add to list
			
	score_label.text = text
	
	# Display winner or tie
	if GameManager.current_question_index + 1 >= GameManager.question_db.size():
		if winners.size() > 1:
			winner_label.text = "Tie: " + " & ".join(winners)
		else:
			winner_label.text = "Winner: " + winners[0]
	else:
		winner_label.text = ""
	
	
#region Debug


# Used to organize debug logs
func _on_log_updated(msg):
	debug_label.text += "\n" + str(msg)
	# Limit to the last 8 lines to prevent overflow
	var lines = debug_label.text.split("\n")
	if lines.size() > 8:
		debug_label.text = "\n".join(lines.slice(-8))


#endregion
