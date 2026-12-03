dofile(ModPath .. "lua/common.lua")

-- Vanilla MenuCallbackHandler:_find_online_games (the server list) sets up two callbacks
-- that use the open menu without checking there is one:
-- - the search_lobby callback calls managers.menu:active_menu().logic:refresh_node(...),
-- - the Steam players-online callback reads active_menu().renderer._node_gui_stack.
-- Both stay registered after the server list closes, so a result that arrives while the
-- menus switch over (joining a lobby) crashes. Local only: the search is still finished,
-- only the redraw of a menu that isn't there is skipped.

local function menu_open()
	local menu = managers.menu and managers.menu:active_menu()
	return menu and menu.logic and menu.renderer and true or false
end

local function skipped(what)
	local line = "skipped " .. what .. ": result arrived with no menu open"
	log("[NetworkCrashGuards] " .. line)
	NetworkCrashGuards.append_log(line)
end

local function guarded_search_callback(mm, callback)
	return function(...)
		if menu_open() then
			return callback(...)
		end
		mm:search_lobby_done()
		skipped("server list refresh")
	end
end

-- Stands in for Steam:sa_handler() during the call: forwards everything to the real
-- handler and wraps the callback given to concurrent_users_callback.
local function guarded_sa_handler(handler)
	local proxy = {}
	function proxy.concurrent_users_callback(_, callback, ...)
		local inner = callback
		if type(callback) == "function" then
			inner = function(...)
				local menu = managers.menu and managers.menu:active_menu()
				local stack = menu and menu.renderer and menu.renderer._node_gui_stack
				if type(stack) == "table" and stack[#stack] then
					return callback(...)
				end
				skipped("players online count")
			end
		end
		return handler:concurrent_users_callback(inner, ...)
	end
	return setmetatable(proxy, {
		__index = function(_, key)
			local value = handler[key]
			if type(value) == "function" then
				return function(_, ...)
					return value(handler, ...)
				end
			end
			return value
		end,
	})
end

local orig_find_online_games = MenuCallbackHandler._find_online_games
function MenuCallbackHandler:_find_online_games(...)
	local matchmake = managers.network and managers.network.matchmake
	if not matchmake or not matchmake.register_callback then
		return orig_find_online_games(self, ...)
	end

	-- Shadow the functions on their tables for this call only. own_* is nil when the
	-- function comes from a class or metatable, so restoring it brings that one back.
	local own_register = rawget(matchmake, "register_callback")
	local orig_register = matchmake.register_callback
	matchmake.register_callback = function(mm, event, callback, ...)
		if event == "search_lobby" and type(callback) == "function" then
			callback = guarded_search_callback(mm, callback)
		end
		return orig_register(mm, event, callback, ...)
	end

	local steam = rawget(_G, "Steam")
	local shadow_steam = type(steam) == "table" and type(steam.sa_handler) == "function"
	local own_sa_handler
	if shadow_steam then
		own_sa_handler = rawget(steam, "sa_handler")
		local orig_sa_handler = steam.sa_handler
		steam.sa_handler = function(st, ...)
			local handler = orig_sa_handler(st, ...)
			if handler == nil then
				return handler
			end
			return guarded_sa_handler(handler)
		end
	end

	orig_find_online_games(self, ...)

	matchmake.register_callback = own_register
	if shadow_steam then
		steam.sa_handler = own_sa_handler
	end
end
