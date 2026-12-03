dofile(ModPath .. "lua/common.lua")

-- Hosts refuse a join (game started, lobby full, kicked earlier, level too low...) with
-- join_request_reply. Vanilla ClientNetworkSession:on_join_request_reply only handles
-- OK, FAILED_CONNECT, AUTH_FAILED and ALREADY_JOINED. For any other code it still takes
-- the join callback and stops the 20 s join timeout, but never calls the callback or
-- drops the host. No error shows, Cancel does nothing (it needs the callback), and we
-- stay in the host's lobby until the link times out (17-33 s), so every other join fails
-- with EOS_Lobby_PresenceLobbyExists. on_auth_request_received handles the full list the
-- same way done here: drop the host and pass the reason to the join callback, which
-- shows the matching dialog and leaves the lobby.
-- Local only: nothing is sent to the host.

-- On by default. Off = vanilla behavior.
NetworkCrashGuards.handle_join_denials = true

local VANILLA_HANDLED = { OK = true, FAILED_CONNECT = true, AUTH_FAILED = true, ALREADY_JOINED = true }

local function reply_name(reply)
	for name, code in pairs(HostNetworkSession.JOIN_REPLY) do
		if code == reply then
			return name
		end
	end
end

local function finish_denied_join(session, reply, cb, server_peer)
	local name = reply_name(reply)
	if VANILLA_HANDLED[name] then
		return
	end

	-- A code this build doesn't know is still a refusal: leave as a failed connection.
	local result = name or "FAILED_CONNECT"
	local line = string.format("join refused by host %s (%s): %s (reply %s); vanilla ignores this reply, left the lobby instead of waiting for the link to time out",
		tostring(server_peer:name()), tostring(server_peer:account_id()), tostring(name or "unknown code"), tostring(reply))
	log("[NetworkCrashGuards] " .. line)
	NetworkCrashGuards.append_log(line)

	session:remove_peer(server_peer, 1)
	cb(result)
end

local orig_on_join_request_reply = ClientNetworkSession.on_join_request_reply
function ClientNetworkSession:on_join_request_reply(reply, ...)
	local cb = self._cb_find_game
	local server_peer = self._server_peer
	local results = { orig_on_join_request_reply(self, reply, ...) }

	-- Vanilla only takes the callback once the reply passed its sender checks, and
	-- the codes it handles drop the host, so this only matches a swallowed refusal.
	if NetworkCrashGuards.handle_join_denials and cb and server_peer and self._cb_find_game == nil and self._server_peer == server_peer then
		local ok, err = pcall(finish_denied_join, self, reply, cb, server_peer)
		if not ok then
			log("[NetworkCrashGuards] join refusal handling failed: " .. tostring(err))
			NetworkCrashGuards.append_log("join refusal handling failed: " .. tostring(err))
		end
	end

	return unpack(results)
end
