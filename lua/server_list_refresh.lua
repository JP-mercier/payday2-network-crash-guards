dofile(ModPath .. "lua/common.lua")

-- Vanilla MenuCallbackHandler:_find_online_games registers a search_lobby callback
-- that calls managers.menu:active_menu().logic:refresh_node(...) without checking
-- for an open menu. The callback stays registered after the server list closes, so
-- a search result that arrives while the menus switch over (joining a lobby) crashes.
-- Local only: the search is still finished, only the list redraw is skipped.
local orig_find_online_games = MenuCallbackHandler._find_online_games
function MenuCallbackHandler:_find_online_games(...)
	local matchmake = managers.network and managers.network.matchmake
	if not matchmake or not matchmake.register_callback then
		return orig_find_online_games(self, ...)
	end

	-- Shadow register_callback on the instance for this call only; own_register is nil
	-- when it comes from the class, so restoring it brings the class method back.
	local own_register = rawget(matchmake, "register_callback")
	local orig_register = matchmake.register_callback
	matchmake.register_callback = function(mm, event, callback)
		if event == "search_lobby" and type(callback) == "function" then
			local inner = callback
			callback = function(...)
				if managers.menu and managers.menu:active_menu() then
					return inner(...)
				end

				mm:search_lobby_done()
				local line = "skipped server list refresh: lobby search finished with no menu open"
				log("[NetworkCrashGuards] " .. line)
				NetworkCrashGuards.append_log(line)
			end
		end

		return orig_register(mm, event, callback)
	end

	orig_find_online_games(self, ...)
	matchmake.register_callback = own_register
end
