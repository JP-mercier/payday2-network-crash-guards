dofile(ModPath .. "lua/common.lua")

-- Vanilla loads another player's outfit (NetworkPeer:_reload_outfit) without checking
-- the ids in it, so an outfit with unknown ids crashes the game:
-- - mask material / pattern: tweak_data.blackmarket.materials[id].texture and
--   textures[id].texture are indexed unchecked.
-- - weapons: vanilla appends "_npc" to the id and passes the unit name it gets for that
--   (nil if unknown) to Idstring. Ids that exist without an _npc twin ("parts", or an
--   id that already ends in _npc) crash the same way, or earlier in
--   unpack_blueprint_from_string.
-- - mask: an unknown mask id crashes later, when the mask is shown.
-- Every vanilla weapon has an _npc twin, and BeardLib replaces custom masks, materials,
-- patterns and weapons with vanilla ones before it sends an outfit, so a real outfit
-- always passes. Mask colors are not checked: vanilla doesn't index them here, and a
-- plain mask legitimately sends "plastic" in the color slot.

local function outfit_problem(outfit_string)
	if type(outfit_string) ~= "string" then
		return "not a string"
	end

	-- Split exactly like BlackMarketManager:unpack_outfit_from_string (mask and weapons)
	-- and mask_blueprint_from_outfit_string (material and pattern, where "nil" is not
	-- turned into the default).
	local raw = string.split(outfit_string, " ")
	local data = {}
	for k, v in pairs(raw) do
		if v ~= "nil" and v ~= "" then
			data[k] = v
		end
	end

	local bm = managers.blackmarket
	local bm_tweak = tweak_data.blackmarket

	local mask_id = data[bm:outfit_string_index("mask")]
	if mask_id and not bm_tweak.masks[mask_id] then
		return "unknown mask " .. tostring(mask_id)
	end

	local material_id = raw[bm:outfit_string_index("mask_material")]
	if material_id and type(bm_tweak.materials[material_id]) ~= "table" then
		return "unknown mask material " .. tostring(material_id)
	end

	local pattern_id = raw[bm:outfit_string_index("mask_pattern")]
	if pattern_id and type(bm_tweak.textures[pattern_id]) ~= "table" then
		return "unknown mask pattern " .. tostring(pattern_id)
	end

	-- The character field is not checked: lobby outfits legitimately carry
	-- placeholders like "locked" that are not in the criminals list.

	local factory = tweak_data.weapon.factory
	for _, slot in ipairs({ "primary", "secondary" }) do
		local factory_id = data[bm:outfit_string_index(slot)]
		if factory_id and (type(factory[factory_id]) ~= "table" or factory_id:find("_npc$") or type(factory[factory_id .. "_npc"]) ~= "table") then
			return string.format("unknown %s weapon %s", slot, tostring(factory_id))
		end
	end
end

local orig_sync_outfit = ConnectionNetworkHandler.sync_outfit
function ConnectionNetworkHandler:sync_outfit(outfit_string, outfit_version, outfit_signature, sender)
	local ok, problem = pcall(outfit_problem, outfit_string)
	if not ok then
		-- A bug in the check itself: let vanilla have the outfit rather than drop everyone's.
		log("[NetworkCrashGuards] outfit check failed, outfit passed on unchecked: " .. tostring(problem))
		problem = nil
	end

	if problem then
		NetworkCrashGuards.report(self, sender, "outfit", string.format("%s | version=%s | %s", problem, tostring(outfit_version), tostring(outfit_string)))
		return
	end

	return orig_sync_outfit(self, outfit_string, outfit_version, outfit_signature, sender)
end
