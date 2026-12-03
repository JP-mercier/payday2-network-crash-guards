dofile(ModPath .. "lua/common.lua")

-- Vanilla TimerGui:_set_jammed(false) writes math.floor(self._time_left or self._current_timer)
-- to the screen and crashes when both are nil, i.e. the timer never started on our side
-- (seen on Black Cat after dropping in: the host unjammed a drill whose start we never got).
-- The crash lands halfway through, before the interaction, base and door states are
-- updated, so vanilla still runs in full with a stand-in time of 0 for the screen text.
-- Local only: nothing is sent and the unjam itself is not dropped.
local orig_set_jammed = TimerGui._set_jammed
function TimerGui:_set_jammed(jammed, ...)
	if jammed or self._time_left or self._current_timer then
		return orig_set_jammed(self, jammed, ...)
	end

	local editor_id = alive(self._unit) and self._unit.editor_id and self._unit:editor_id() or "?"
	local line = string.format("unjammed a timer that never started (unit editor_id %s, level %s, %s), showed 0 s instead of crashing", tostring(editor_id), tostring(Global.level_data and Global.level_data.level_id), Network:is_server() and "host" or "client")
	log("[NetworkCrashGuards] " .. line)
	NetworkCrashGuards.append_log(line)

	self._time_left = 0
	orig_set_jammed(self, jammed, ...)
	self._time_left = nil
end
