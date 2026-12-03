dofile(ModPath .. "lua/common.lua")

-- sync_game_settings (job, level, difficulty) and sync_stage_settings (level, stage) are
-- host-to-client messages, but vanilla applies them from any connected player. A client
-- sending a bad level sets the host's level to nil mid-game; in my game (2026-11-19) the
-- host then crashed on the next drop-in, while sending the queued messages to the new
-- player. BeardLib's custom-heist versions on the mod chat channel feed the same
-- handlers, also without a host check. Only accept them from the host. BeardLib passes
-- the real sender to these handlers, so the host's custom-heist sync still goes through.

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

local orig_sync_stage_settings = ConnectionNetworkHandler.sync_stage_settings
function ConnectionNetworkHandler:sync_stage_settings(level_id_index, stage_num, alternative_stage, interupt_stage_level_id, sender)
	local peer = self._verify_sender(sender)
	local problem = not_host_problem(peer)
	if problem then
		NetworkCrashGuards.report_peer(peer, "game settings change", string.format("%s | stage settings: level=%s stage=%s",
			problem, tostring(level_id_index), tostring(stage_num)))
		return
	end

	return orig_sync_stage_settings(self, level_id_index, stage_num, alternative_stage, interupt_stage_level_id, sender)
end

-- BeardLib's own custom-heist sync messages arrive on the mod chat channel. Its
-- game-settings receiver opens the "Custom Heist Alert" download dialog, with a heist
-- name, GitHub/ModWorkshop id and provider all chosen by the sender: "Yes" downloads and
-- installs that archive as a map mod, "No" or a failed download disconnects us (as host:
-- ends the lobby). It doesn't wait for the answer: the same handler then applies the
-- settings (continue_sync), which for a fake heist sets our level to nil. These three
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
			-- BeardLib opens its dialog before it looks the sender up, so an unknown sender
			-- is dropped too.
			local problem = session and not peer and "unknown sender" or not_host_problem(peer)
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
