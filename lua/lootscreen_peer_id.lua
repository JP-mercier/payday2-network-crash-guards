dofile(ModPath .. "lua/common.lua")

-- Our own peer id is only set by the host's join_request_reply. If that reply never
-- arrives but the host still loads us in (seen 2026-11-13: the first
-- host packet came 11 s late, then ok_to_load_level with no reply), the local peer
-- keeps id 0. Leaving then crashes: every leave rebuilds the game states
-- (CrimeSpreeManager:on_left_lobby -> change_gamemode_by_name), which builds the
-- loot screen, and HUDLootScreen:init indexes the panel of the local peer id.
-- There are panels for 1..4 only, so id 0 gives nil and the game crashes
-- ("access violation" in crash.txt, script stack ending in setup_lootscreen_hud).
--
-- Local only: a peer id outside 1..max_players is shown as slot 1 on the loot screen.
-- Nothing is sent and the real peer id is untouched.
local orig_get_local_peer_id = HUDLootScreen.get_local_peer_id
local reported = false

function HUDLootScreen:get_local_peer_id(...)
	local id = orig_get_local_peer_id(self, ...)
	if type(id) == "number" and id >= 1 and id <= tweak_data.max_players then
		return id
	end

	if not reported then
		reported = true
		local line = string.format("loot screen got local peer id %s (join reply never arrived?), used slot 1 instead of crashing", tostring(id))
		log("[NetworkCrashGuards] " .. line)
		NetworkCrashGuards.append_log(line)
	end
	return 1
end
