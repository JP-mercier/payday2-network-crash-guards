dofile(ModPath .. "lua/common.lua")

-- Vanilla HUDManager:teammate_progress indexes tweak_data.interaction[id] (type 1)
-- and tweak_data.equipments[id] (type 2) without checking them, and animates the
-- progress circle with the timer, so an unknown id or a missing timer crashes.
local function progress_problem(type_index, enabled, tweak_data_id, timer)
	if type_index == 1 then
		if type(tweak_data.interaction[tweak_data_id]) ~= "table" then
			return "unknown interaction " .. tostring(tweak_data_id)
		end
	elseif type_index == 2 then
		if enabled and type(tweak_data.equipments[tweak_data_id]) ~= "table" then
			return "unknown equipment " .. tostring(tweak_data_id)
		end
	elseif type_index ~= 3 then
		return "unknown type " .. tostring(type_index)
	end

	if enabled and type(timer) ~= "number" then
		return "bad timer " .. tostring(timer)
	end
end

local orig_sync_teammate_progress = UnitNetworkHandler.sync_teammate_progress
function UnitNetworkHandler:sync_teammate_progress(type_index, enabled, tweak_data_id, timer, success, sender)
	local problem = progress_problem(type_index, enabled, tweak_data_id, timer)
	if problem then
		NetworkCrashGuards.report(self, sender, "teammate progress", string.format("%s (type=%s enabled=%s timer=%s)", problem, tostring(type_index), tostring(enabled), tostring(timer)))
		return
	end

	return orig_sync_teammate_progress(self, type_index, enabled, tweak_data_id, timer, success, sender)
end
