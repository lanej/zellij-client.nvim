local Direction = require("zellij.protobuf").enum("Direction")
local directions = {
	left = Direction.DIRECTION_LEFT,
	down = Direction.DIRECTION_DOWN,
	up = Direction.DIRECTION_UP,
	right = Direction.DIRECTION_RIGHT,
}

return function(pane, direction)
	local focus = { source_pane_id = pane }
	if direction ~= "previous" then
		focus.direction = assert(directions[direction], "Invalid direction")
	end
	coroutine.yield({ focus_from_pane = focus }, { terminal_id = pane })
end
