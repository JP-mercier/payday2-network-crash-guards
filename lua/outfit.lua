dofile(ModPath .. "lua/common.lua")

-- Vanilla hands a peer's outfit string to the engine unchecked, so a string with
-- shifted or unknown ids (e.g. a character name in the mask slot) crashes with an
-- access violation while loading the mask/weapon units. Validate the ids first,
-- parsing exactly like BlackMarketManager:unpack_outfit_from_string.

local function outfit_problem(outfit_string)
	if type(outfit_string) ~= "string" then
		return "not a string"
	end

	local data = string.split(outfit_string, " ")
	for k, v in pairs(data) do
		if v == "nil" or v == "" then
			data[k] = nil
		end
	end

	local bm = managers.blackmarket
	local function field(name)
		return data[bm:outfit_string_index(name)]
	end

	local mask_id = field("mask")
	if mask_id and not tweak_data.blackmarket.masks[mask_id] then
		return "unknown mask " .. tostring(mask_id)
	end

	-- The character field is not checked: lobby outfits legitimately carry
	-- placeholders like "locked" that are not in the criminals list.

	for _, slot in ipairs({ "primary", "secondary" }) do
		local factory_id = field(slot)
		if factory_id and not tweak_data.weapon.factory[factory_id] then
			return string.format("unknown %s weapon %s", slot, tostring(factory_id))
		end
	end
end

local orig_sync_outfit = ConnectionNetworkHandler.sync_outfit
function ConnectionNetworkHandler:sync_outfit(outfit_string, outfit_version, outfit_signature, sender)
	local ok, problem = pcall(outfit_problem, outfit_string)
	if not ok then
		problem = "parse error: " .. tostring(problem)
	end

	if problem then
		NetworkCrashGuards.report(self, sender, "outfit", string.format("%s | version=%s | %s", problem, tostring(outfit_version), tostring(outfit_string)))
		return
	end

	return orig_sync_outfit(self, outfit_string, outfit_version, outfit_signature, sender)
end
