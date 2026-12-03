dofile(ModPath .. "lua/common.lua")

-- Vanilla only opens a connection to a teammate the host introduces (peer_handshake)
-- if the host link's protocol is already known, and that is only set by
-- join_request_reply. If the host's peer_handshake arrives first, the teammate is
-- added with no connection, and nothing ever gives it one. A client then can't load
-- (Setup:block_exec waits on BaseNetworkSession:is_ready_to_close, which needs every
-- peer to have an rpc) and can't leave either (closing waits on the same check), so
-- the game sits on the loading screen forever.
--
-- When the join reply arrives, find peers left without a connection that way.
-- With repair_late_peer_links on, open the connection exactly like peer_handshake
-- would have; otherwise only log it.

-- On by default. The repair opens a connection to the teammate and tells the host
-- (connection_established), the same messages vanilla sends for every other teammate.
NetworkCrashGuards.repair_late_peer_links = true

local function repair(session)
	local mm = SystemInfo:matchmaking_protocol()
	if session._server_protocol ~= mm then
		return
	end

	for peer_id, peer in pairs(session._peers) do
		if peer ~= session._server_peer and not peer:rpc() and peer:user_id() then
			local who = string.format("%d:%s (%s)", peer_id, tostring(peer:name()), tostring(peer:account_id()))

			if NetworkCrashGuards.repair_late_peer_links then
				local rpc = Network:handshake(peer:user_id(), nil, mm)
				Network:add_co_client(rpc)
				peer:set_rpc(rpc)
				session:chk_send_connection_established(peer:name(), peer:user_id(), peer)
				NetworkCrashGuards.append_log("opened missing connection to " .. who .. " (host introduced them before replying to our join)")
			else
				NetworkCrashGuards.append_log("teammate " .. who .. " has no connection (host introduced them before replying to our join); loading will hang. Set repair_late_peer_links = true in lua/late_peer_link.lua to repair")
			end
		end
	end
end

local orig_on_join_request_reply = ClientNetworkSession.on_join_request_reply
function ClientNetworkSession:on_join_request_reply(reply, ...)
	local results = { orig_on_join_request_reply(self, reply, ...) }

	if reply == 1 and type(self._peers) == "table" then
		local ok, err = pcall(repair, self)
		if not ok then
			log("[NetworkCrashGuards] late peer link check failed: " .. tostring(err))
		end
	end

	return unpack(results)
end
