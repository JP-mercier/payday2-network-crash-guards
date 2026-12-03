dofile(ModPath .. "lua/common.lua")

-- sync_game_settings (job, level, difficulty) is a host-to-client message, but
-- vanilla applies it from any connected peer. BeardLib's "BeardLib_sync_game_settings"
-- chat-channel message feeds the same handler, also without a host check. A client
-- sending "x|x|x" sets the host's level and difficulty to nil mid-game; the next
-- drop-in then gets a join reply with no level and the host crashes natively while
-- flushing the queued messages to that peer (2026-11-19). Only accept it from the host.

-- Returns why the sender may not change the game settings, or nil if it is our host.
local function not_host_problem(peer)
	local session = managers.network and managers.network:session()
	if not session or not peer then
		return nil
	end
	if session:is_host() then
		return "we are the host"
	elseif peer ~= session:server_peer() then
		return "sender is not the host"
	end
end

local orig_sync_game_settings = ConnectionNetworkHandler.sync_game_settings
function ConnectionNetworkHandler:sync_game_settings(job_index, level_id_index, difficulty_index, one_down, weekly_skirmish, sender)
	local peer = self._verify_sender(sender)
	local problem = not_host_problem(peer)
	if problem then
		NetworkCrashGuards.report_peer(peer, "game settings change", string.format("%s | job=%s level=%s difficulty=%s one_down=%s",
			problem, tostring(job_index), tostring(level_id_index), tostring(difficulty_index), tostring(one_down)))
		return
	end

	return orig_sync_game_settings(self, job_index, level_id_index, difficulty_index, one_down, weekly_skirmish, sender)
end

-- BeardLib's own custom-heist sync messages arrive on the mod chat channel. Its
-- game-settings receiver opens the "Custom Heist Alert" download dialog BEFORE it
-- reaches the handler above, with a heist name, GitHub/ModWorkshop id and provider
-- all chosen by the sender: "Yes" downloads and installs that archive as a map mod,
-- "No" or a failed download disconnects us (as host: ends the lobby). These three
-- messages are only ever sent by the host, so drop them from anyone else.
local HOST_ONLY_MOD_MESSAGES = {
	BeardLib_sync_game_settings = true,
	BeardLib_sync_stage_settings = true,
	BeardLib_lobby_sync_update_level_id = true,
}

if NetworkHelper and not NetworkCrashGuards.mod_message_filter then
	NetworkCrashGuards.mod_message_filter = true

	local orig_on_data_received = NetworkHelper.OnDataReceived
	function NetworkHelper:OnDataReceived(sender, id, data, ...)
		if HOST_ONLY_MOD_MESSAGES[id] then
			local session = managers.network and managers.network:session()
			local peer = session and session:peer(sender)
			local problem = not_host_problem(peer)
			if problem then
				local shown = tostring(data):gsub("%s+", " ")
				if #shown > 200 then
					shown = shown:sub(1, 200) .. "..(" .. #tostring(data) .. ")"
				end
				NetworkCrashGuards.report_peer(peer, "game settings change", string.format("%s | %s | %s", problem, tostring(id), shown))
				return
			end
		end

		return orig_on_data_received(self, sender, id, data, ...)
	end
end
