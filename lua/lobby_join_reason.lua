dofile(ModPath .. "lua/common.lua")

-- Vanilla NetworkMatchMakingSTEAM:join_server shows "Failed joining game" for anything but
-- "success" from Steam:join_lobby, so a full lobby, a closed one and "still in another lobby"
-- all look the same. Show the matching dialog instead (vanilla ones where they exist), and
-- add the error code to the generic one otherwise.
--
-- "Still in your previous lobby" (EOS_Lobby_PresenceLobbyExists): Epic keeps the last lobby
-- for 10-90 s after the game left it, and the engine has no other way to leave it than the
-- leave_lobby vanilla already called. The dialog offers "Join when it closes": it leaves the
-- old lobby once more, then retries the join quietly every few seconds and joins as soon as
-- Epic lets it. Nothing happens unless that button is pressed.
--
-- With abort_self_host_joins on, a lobby whose host id is our own EOS id is left at once.
-- Those joins connect the game to itself and always fail after the 20 s timeout, and the
-- lobby then blocks every other join for a while. Local only: nothing is sent to anyone.

-- On by default. Off = vanilla behavior (wait 20 s for the join to time out).
NetworkCrashGuards.abort_self_host_joins = true

local WAIT_STEP = 3
local WAIT_MAX = 90
local WAIT_DIALOG = "ncg_wait_previous_lobby"
local WAIT_CALL = "NetworkCrashGuards_wait_previous_lobby"

-- Runs fn with tbl[key] = value, then restores the field. A field that came from the class or
-- metatable is restored by setting nil. Not wrapped in pcall: a Lua error crashes the game
-- anyway, and this keeps the original stack in crash.txt (the game's Lua has no xpcall).
local function with_field(tbl, key, value, fn, ...)
	local own = rawget(tbl, key)
	tbl[key] = value
	local results = { fn(...) }
	tbl[key] = own
	return unpack(results)
end

local function show_dialog(text, extra_button)
	local buttons = {}
	if extra_button then
		table.insert(buttons, extra_button)
	end
	table.insert(buttons, { text = managers.localization:text("dialog_ok"), cancel_button = true })
	managers.system_menu:show({
		title = managers.localization:text("dialog_error_title"),
		text = text,
		button_list = buttons
	})
end

-- Last lobby joined through join_server. Kept in Global so it survives the script reload
-- between menu and heist.
local function remember_lobby(room_id, handler)
	Global.ncg_last_joined_lobby = { room_id = room_id, handler = handler }
end

-- The engine's leave_lobby does nothing on a lobby whose callbacks were never set up: on
-- 2026-11-25 (12:16 and 12:27) leave_lobby on a just-joined lobby returned without error, the
-- EOS log (EOS P2P Logger) never showed "CloseConnection LeavingLobby", and every later join
-- failed with PresenceLobbyExists until the game was restarted. Vanilla always calls
-- setup_callbacks right after a successful join, before any leave, and its leaves always show up
-- in the EOS log. So set it up first, with callbacks that do nothing (we are leaving anyway).
local function noop() end
local function really_leave(handler)
	local setup_ok, setup_err = pcall(function()
		handler:setup_callbacks(noop, noop, noop)
	end)
	local ok, err = pcall(function()
		handler:leave_lobby()
	end)
	local note = setup_ok and "" or ("setup_callbacks failed: " .. tostring(setup_err) .. "; ")
	return ok, note .. (ok and "" or tostring(err))
end

local function leave_previous_lobby()
	local network = managers.network
	local matchmake = network and network.matchmake
	local session = network and network:session()
	local done = {}

	-- A client session or lobby that vanilla still holds: same teardown as vanilla's failed join.
	if matchmake and (matchmake.lobby_handler or session) and not (session and session:is_host()) then
		matchmake:leave_game()
		if network.voice_chat then
			network.voice_chat:destroy_voice()
		end
		if session then
			network:queue_stop_network()
		end
		table.insert(done, "left the current client session")
	end

	-- The lobby we joined last, which vanilla already left once: leave it again.
	local last = Global.ncg_last_joined_lobby
	if last and last.handler then
		local ok, note = really_leave(last.handler)
		table.insert(done, (ok and ("left lobby " .. tostring(last.room_id) .. " again (callbacks set up first)")
			or ("leaving lobby " .. tostring(last.room_id) .. " failed")) .. (note ~= "" and (": " .. note) or ""))
	end

	if #done == 0 then
		table.insert(done, "no previous lobby known")
	end
	return table.concat(done, ", ")
end

---------------------------------------------------------------------------------------------
-- "Join when it closes": retry the join quietly until Epic releases the previous lobby.

local wait -- { room_id, is_invite, attempts, started, in_flight, cancelled }

local function stop_waiting()
	DelayedCalls:Remove(WAIT_CALL)
	if managers.system_menu then
		managers.system_menu:close(WAIT_DIALOG)
	end
	wait = nil
end

local function attempt_join()
	if not wait or wait.cancelled then
		return
	end
	local network = managers.network
	if not network or not network.matchmake or network:session() then
		NetworkCrashGuards.append_log("waiting for previous lobby: stopped, a session is active")
		stop_waiting()
		return
	end
	wait.attempts = wait.attempts + 1
	wait.in_flight = true
	network.matchmake:join_server(wait.room_id, true, false, wait.is_invite)
end

local function start_waiting(room_id, is_invite)
	stop_waiting()
	local how = leave_previous_lobby()
	NetworkCrashGuards.append_log(string.format("still in previous lobby: waiting to join %s (%s)", tostring(room_id), how))

	wait = { room_id = room_id, is_invite = is_invite, attempts = 0, started = os.time() }
	managers.system_menu:show({
		id = WAIT_DIALOG,
		indicator = true,
		title = managers.localization:text("dialog_joining_lobby_title"),
		text = string.format("Waiting for your previous lobby to close. You'll join automatically as soon as it does (checking every %d s, for up to %d s).", WAIT_STEP, WAIT_MAX),
		button_list = {
			{
				text = managers.localization:text("dialog_cancel"),
				cancel_button = true,
				callback_func = function()
					if not wait then
						return
					end
					NetworkCrashGuards.append_log(string.format("waiting for previous lobby: cancelled after %d tries", wait.attempts))
					if wait.in_flight then
						wait.cancelled = true -- the reply still on its way is dropped below
						DelayedCalls:Remove(WAIT_CALL)
					else
						stop_waiting()
					end
				end
			}
		}
	})
	DelayedCalls:Add(WAIT_CALL, 1, attempt_join)
end

-- Returns true when the result belongs to a waiting retry and must not reach vanilla.
local function handle_waiting_result(room_id, result)
	if not wait or wait.room_id ~= room_id or not wait.in_flight then
		return false
	end
	wait.in_flight = false
	local still_there = tostring(result):find("PresenceLobbyExists", 1, true) ~= nil

	if wait.cancelled then
		stop_waiting()
		return still_there -- a join that went through after Cancel goes on normally
	end

	local waited = os.time() - wait.started
	if still_there and waited + WAIT_STEP <= WAIT_MAX then
		DelayedCalls:Add(WAIT_CALL, WAIT_STEP, attempt_join)
		return true
	end

	NetworkCrashGuards.append_log(string.format("waiting for previous lobby: %s after %d tries (%d s)",
		still_there and "gave up" or ("join result " .. tostring(result)), wait.attempts, waited))
	stop_waiting()
	return false
end

---------------------------------------------------------------------------------------------

local function dialog_for(result, room_id, is_invite)
	result = tostring(result)
	if result:find("TooManyPlayers", 1, true) then
		return "lobby is full", function(menu) menu:show_game_is_full() end
	elseif result:find("NotFound", 1, true) then
		return "lobby no longer exists", function(menu) menu:show_game_no_longer_exists() end
	elseif result:find("NoPermission", 1, true) then
		-- Seen 2026-11-14 when rejoining a lobby whose host had just kicked us.
		return "not allowed in", function()
			show_dialog("This lobby won't let you in. Usually the host kicked you from it, or it's private or invite-only. Other lobbies are fine.")
		end
	elseif result:find("PresenceLobbyExists", 1, true) then
		return "still in previous lobby", function()
			show_dialog("You're still in your previous lobby: Epic hasn't released it yet (usually 10-90 s).", {
				text = "Join when it closes",
				callback_func = function()
					start_waiting(room_id, is_invite)
				end
			})
		end
	end
	return "error code added", function()
		show_dialog(managers.localization:text("dialog_err_failed_joining_lobby") .. "\n\n(" .. result .. ")")
	end
end

-- A lobby whose host id is our own EOS id: the handshake would go to ourselves.
local function is_self_hosted(handler)
	if type(DistributionMatchmaking) ~= "userdata" and type(DistributionMatchmaking) ~= "table" then
		return false
	end
	local ok, _, host_id = pcall(function()
		return handler:get_server_details()
	end)
	local own_ok, own_id = pcall(function()
		return DistributionMatchmaking:user_id()
	end)
	return ok and own_ok and host_id ~= nil and own_id ~= nil and tostring(host_id) == tostring(own_id), host_id
end

local function abort_self_hosted(room_id, handler, host_id)
	local data_ok, data = pcall(function()
		return handler:get_lobby_data()
	end)
	data = data_ok and type(data) == "table" and data or {}
	local ok, note = really_leave(handler)
	NetworkCrashGuards.append_log(string.format("lobby %s points to our own id %s as host (owner %s / %s, owner_matchmaking_userid %s): left it at once instead of timing out after 20 s (%s)",
		tostring(room_id), tostring(host_id), tostring(data.owner_name), tostring(data.owner_id), tostring(data.owner_matchmaking_userid),
		ok and ("leave sent, callbacks set up first" .. (note ~= "" and ("; " .. note) or "")) or ("leave failed: " .. note)))
	managers.system_menu:close("join_server")
	show_dialog("This lobby lists your own account as its host (an Epic lobby glitch), so joining it can't work. Left it right away; pick another lobby.")
end

local function handle_result(inner, room_id, is_invite, result, ...)
	local handler = (...)
	if result == "success" then
		remember_lobby(room_id, handler)
	end

	if handle_waiting_result(room_id, result) then
		return
	end

	if result == "success" and NetworkCrashGuards.abort_self_host_joins and handler then
		local self_hosted, host_id = is_self_hosted(handler)
		if self_hosted then
			return abort_self_hosted(room_id, handler, host_id)
		end
	end

	local menu = managers.menu
	if result == "success" or not menu then
		return inner(result, ...)
	end

	local label, show = dialog_for(result, room_id, is_invite)
	local vanilla_show = menu.show_failed_joining_dialog
	local function show_reason()
		NetworkCrashGuards.append_log(string.format("lobby join failed (%s): showed \"%s\" instead of \"Failed joining game\"", tostring(result), label))
		local ok, err = pcall(show, menu)
		if not ok then
			log("[NetworkCrashGuards] lobby join reason dialog failed: " .. tostring(err))
			vanilla_show(menu)
		end
	end

	return with_field(menu, "show_failed_joining_dialog", show_reason, inner, result, ...)
end

local orig_join_server = NetworkMatchMakingSTEAM.join_server
function NetworkMatchMakingSTEAM:join_server(room_id, skip_showing_dialog, quickplay, is_invite, ...)
	if type(Steam) ~= "table" or type(Steam.join_lobby) ~= "function" then
		return orig_join_server(self, room_id, skip_showing_dialog, quickplay, is_invite, ...)
	end

	-- Wrap the lobby callback of this join only.
	local orig_join = Steam.join_lobby
	local function join_lobby(steam, lobby_room_id, cb, ...)
		if type(cb) == "function" then
			local inner = cb
			cb = function(...)
				return handle_result(inner, room_id, is_invite, ...)
			end
		end
		return orig_join(steam, lobby_room_id, cb, ...)
	end

	return with_field(Steam, "join_lobby", join_lobby, orig_join_server, self, room_id, skip_showing_dialog, quickplay, is_invite, ...)
end
