NetworkCrashGuards = NetworkCrashGuards or { notified = {} }
-- The BLT log is overwritten on restart, so reports also go to a file of our own.
NetworkCrashGuards.log_path = NetworkCrashGuards.log_path or (ModPath .. "logs/guards.log")

function NetworkCrashGuards.append_log(line)
	local file = io.open(NetworkCrashGuards.log_path, "a")
	if file then
		file:write(os.date("%Y-%m-%d %H:%M:%S  ") .. line .. "\n")
		file:close()
	end
end

-- Logs a dropped message and shows a one-time local chat line per peer and kind.
function NetworkCrashGuards.report(handler, sender, kind, detail)
	NetworkCrashGuards.report_peer(handler._verify_sender(sender), kind, detail)
end

function NetworkCrashGuards.report_peer(peer, kind, detail)
	local who = peer and string.format("%d:%s (%s)", peer:id(), tostring(peer:name()), tostring(peer:account_id())) or "unknown sender"
	local line = string.format("dropped %s from %s: %s", kind, who, detail)
	log("[NetworkCrashGuards] " .. line)
	NetworkCrashGuards.append_log(line)

	local key = kind .. "/" .. tostring(peer and peer:account_id() or "unknown")
	if not NetworkCrashGuards.notified[key] and managers.chat then
		NetworkCrashGuards.notified[key] = true
		managers.chat:_receive_message(ChatManager.GAME, "Crash guard", string.format("Blocked a crashing %s from %s", kind, peer and tostring(peer:name()) or "an unknown player"), Color(1, 0.6, 0.2))
	end
end
