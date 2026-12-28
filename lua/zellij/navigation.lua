local Direction = require("zellij.protobuf").enum("Direction")
local directions = {
	left = Direction.DIRECTION_LEFT,
	down = Direction.DIRECTION_DOWN,
	up = Direction.DIRECTION_UP,
	right = Direction.DIRECTION_RIGHT,
}

return function(pane, direction)
	local function query(name, json)
		local output = coroutine.yield(
			{ [name] = json and { output_json = true } or {} },
			{ terminal_id = pane, read_only = true, expect_output = true }
		)
		return json and vim.json.decode(output) or output
	end
	local function owner()
		local rows = vim.split(query("list_clients"), "\n", { trimempty = true })
		assert(
			rows[1] and rows[1]:match("^CLIENT_ID%s+ZELLIJ_PANE_ID%s+RUNNING_COMMAND%s*$"),
			"Invalid Zellij client listing"
		)
		assert(#rows <= 2, "Pane navigation needs one attached client")
		local attached = {}
		for _, tab in ipairs(query("list_tabs", true)) do
			for _, id in ipairs(tab.other_focused_clients) do
				attached[id] = tab
			end
		end
		local count, client, tab = 0, nil, nil
		for id, focused_tab in pairs(attached) do
			count, client, tab = count + 1, id, focused_tab
		end
		assert(count == 1, "Pane navigation needs one attached client")
		if rows[2] then
			local listed, source = rows[2]:match("^(%d+)%s+(%S+)")
			assert(tonumber(listed) == client, "Cannot establish the active Zellij client")
			if source ~= "terminal_" .. pane then
				return nil
			end
		end
		for _, source in ipairs(query("list_panes", true)) do
			if not source.is_plugin and source.id == pane then
				if
					source.is_focused
					and not source.is_suppressed
					and not source.is_fullscreen
					and source.tab_id == tab.tab_id
					and not tab.is_fullscreen_active
				then
					return client
				end
				return nil
			end
		end
		error("The calling Zellij pane no longer exists")
	end
	local client = owner()
	if not client or owner() ~= client then
		return
	end
	local action = direction == "previous" and { focus_last_pane = {} }
		or { move_focus = { direction = assert(directions[direction], "Invalid direction") } }
	coroutine.yield(action, { terminal_id = pane, client_id = client })
end
