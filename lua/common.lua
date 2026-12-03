NetworkCrashGuards = NetworkCrashGuards or { notified = {} }
-- The BLT log is overwritten on restart, so reports also go to a file of our own.
NetworkCrashGuards.log_path = NetworkCrashGuards.log_path or (ModPath .. "logs/guards.log")

-- The log is started over (previous one kept as guards.old.log) once it passes this size.
NetworkCrashGuards.max_log_bytes = NetworkCrashGuards.max_log_bytes or 256 * 1024

local function rotate_log()
	local path = NetworkCrashGuards.log_path
	local file = io.open(path, "r")
	if not file then
		return
	end
	local size = file:seek("end")
	file:close()
	if size and size > NetworkCrashGuards.max_log_bytes then
		local old = path:gsub("%.log$", ".old.log")
		os.remove(old)
		os.rename(path, old)
	end
end

function NetworkCrashGuards.append_log(line)
	if not NetworkCrashGuards.log_checked then
		NetworkCrashGuards.log_checked = true
		pcall(rotate_log)
	end
	local file = io.open(NetworkCrashGuards.log_path, "a")
	if not file and not NetworkCrashGuards.log_dir_made then
		-- Fresh install: the logs folder doesn't exist yet and io.open can't create it.
		NetworkCrashGuards.log_dir_made = true
		local dir = NetworkCrashGuards.log_path:match("^(.*)/[^/]*$")
		local blt_file = rawget(_G, "file")
		local sysfs = rawget(_G, "SystemFS")
		if dir and blt_file and blt_file.CreateDirectory then
			pcall(blt_file.CreateDirectory, dir)
		elseif dir and sysfs and sysfs.make_dir then
			pcall(sysfs.make_dir, sysfs, dir)
		end
		file = io.open(NetworkCrashGuards.log_path, "a")
	end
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
