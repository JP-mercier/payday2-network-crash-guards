dofile(ModPath .. "lua/common.lua")

-- Vanilla _do_shotgun_push calls unit:movement():get_action(1) after only an
-- alive() check, so a push for a player husk, turret or prop crashes the client.
local function describe_unit(unit)
	local base = unit:base()
	local tweak = base and base._tweak_table
	return string.format("%s%s", tostring(unit:name()), tweak and (" tweak=" .. tostring(tweak)) or "")
end

local orig_sync_shotgun_push = UnitNetworkHandler.sync_shotgun_push
function UnitNetworkHandler:sync_shotgun_push(unit, hit_pos, dir, distance, attacker, sender)
	local mov_ext = alive(unit) and unit:movement()
	if mov_ext and type(mov_ext.get_action) ~= "function" then
		NetworkCrashGuards.report(self, sender, "shotgun push", "unit without get_action: " .. describe_unit(unit))
		return
	end

	return orig_sync_shotgun_push(self, unit, hit_pos, dir, distance, attacker, sender)
end
