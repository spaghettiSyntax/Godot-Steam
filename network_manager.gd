extends Node


# Debug
signal log_updated(message)
var connected_to_steam: bool = false


signal connected_to_server
signal disconnected_from_server
signal lobby_list_updated(lobbies)


var peer = SteamMultiplayerPeer.new()
var current_lobby_id: int = 0


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	OS.set_environment("SteamAppId", "480")
	OS.set_environment("SteamGameId", "480")
	
	# Initialize Steam
	Steam.steamInit()
	
	# Check if it worked
	var is_running = Steam.isSteamRunning()
	
	if not is_running:
		# printerr prints the Error in the section of the error section of Output in your editor
		printerr("Steam is NOT running. Is your Steam client open?")
		
		# Debug
		connected_to_steam = false
	else:
		connected_to_steam = true
		
	# Connect the callbacks so we know when connected
	Steam.lobby_created.connect(_on_lobby_created)
	Steam.lobby_match_list.connect(_on_lobby_match_list)
	Steam.lobby_joined.connect(_on_lobby_joined)
	Steam.join_requested.connect(_on_join_requested)
	
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	
	check_command_line()


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	# This keeps the connection alive
	Steam.run_callbacks()


func host_game():
	send_log("Attempting to Host...")
	
	# Create the Host Peer
	peer.create_host(0)
	
	# Tell Godot to use this peer for its Multiplayer API
	multiplayer.multiplayer_peer = peer
	
	# Tell Steam to make a Lobby (Public, Max 8 players)
	Steam.createLobby(Steam.LOBBY_TYPE_PUBLIC, 8)
	
	
func _on_lobby_created(connect_result, lobby_id):
	if connect_result == 1:
		send_log("Created Lobby: " + str(lobby_id))
		
		# Set the lobby name so others can see it
		Steam.setLobbyData(lobby_id, "name", str(Steam.getPersonaName()) + "'s Lobby")
		
		# Allow people to join vis Steam Friends list
		Steam.setLobbyJoinable(lobby_id, true)
		
		# Helps the "Join Game" button to work
		Steam.setRichPresence("connect", "+connect_lobby " + str(lobby_id))
		

func _on_lobby_match_list(lobbies: Array):
	send_log("Found " + str(lobbies.size()) + " lobbies.")
	lobby_list_updated.emit(lobbies)
	
	
func _on_lobby_joined(lobby_id, _permissions, _locked, response):
	if response == Steam.CHAT_ROOM_ENTER_RESPONSE_SUCCESS:
		current_lobby_id = lobby_id
		send_log("Joined Lobby!")
		
		# P2P Handshake
		var host_id = Steam.getLobbyOwner(lobby_id)
		if host_id != Steam.getSteamID():
			send_log("Connecting P2P to Host: " + str(host_id))
			peer.create_client(host_id)
			multiplayer.multiplayer_peer = peer
		connected_to_server.emit()
	else:
		send_log("Join Failed. Code: " + str(response))
		
		
func refresh_lobby_list():
	send_log("Requesting Lobby List...")
	Steam.addRequestLobbyListDistanceFilter(Steam.LOBBY_DISTANCE_FILTER_WORLDWIDE)
	Steam.requestLobbyList()
		
		
func _on_join_requested(lobby_id, _friend_id):
	send_log("Friend Invite received! Joining...")
	
	# If we are already in a game, leave it first
	if current_lobby_id != 0:
		disconnect_from_server()
		# Wait a tiny a bit for the cleanup to finish
		await get_tree().create_timer(0.2).timeout
		
	join_game(lobby_id)
		
		
func join_game(lobby_id):
	send_log("Joining Lobby ID: " + str(lobby_id))
	current_lobby_id = lobby_id
	
	# Clear old peer if exists
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	
	# Join Steam Chat
	Steam.joinLobby(lobby_id)
	

# To catch when "Join Game" is selected while game is closed
# Steam launches with the argument +connect_lobby <LobbyID>
# We need to catch that
func check_command_line():
	var args = OS.get_cmdline_args()
	
	# Loop through arguments to find the connect command
	for arg in args:
		# Steam sends "+connect_lobby <LobbyID>"
		if arg == "+connect_lobby" and args.size() > 1:
			# The NEXT argument should be the ID
			var lobby_id_index = args.find(arg) + 1
			if lobby_id_index < args.size():
				var lobby_id = int(args[lobby_id_index])
				# Small delay to let Steam finish initiliazing
				send_log("Found Launch Invite! Joining " + str(lobby_id))
				await get_tree().create_timer(1.0).timeout
				join_game(lobby_id)


func disconnect_from_server():
	# Close Multiplayer Peer
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	# Leave Current Steam Lobby
	if current_lobby_id != 0:
		Steam.leaveLobby(current_lobby_id)
		current_lobby_id = 0
		
	disconnected_from_server.emit()
	
	
func _on_peer_connected(id):
	send_log("P2P Connection Established: " + str(id))
	
	
func _on_peer_disconnected(id):
	send_log("Peer Disconnected: " + str(id))
	
	
func _on_server_disconnected():
	send_log("Host left. Disconnecting...")
	disconnect_from_server()
	

func set_lobby_lock(locked: bool):
	# Make sure there's a lobby to lock
	if current_lobby_id == 0:
		return
		
	Steam.setLobbyJoinable(current_lobby_id, !locked)
	send_log("Lobby Locked: " + str(locked))


#region Debug


func send_log(msg):
	print(msg) # Print to the editor
	log_updated.emit(msg) # Emit to the UI Label
	
	
#endregion
