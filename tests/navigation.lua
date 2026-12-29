local function check(mode)
	local resolutions, moves, reads = 0, 0, 0
	local client = assert(require("zellij").current({
		terminal_id = 0,
		resolve = function(_, done)
			resolutions = resolutions + 1
			local identity = { "/session", 1, resolutions }
			if done then
				done(identity)
			else
				return identity
			end
		end,
	}))
	function client:request(action, options, done)
		assert(options.terminal_id == 0)
		if options.read_only then
			reads = reads + 1
		end
		if mode == "loss" and reads == 5 then
			return done("EOF", nil, nil, true)
		end
		local id = mode == "changed" and reads > 3 and 2 or resolutions
		if action.list_clients then
			local header = "CLIENT_ID ZELLIJ_PANE_ID RUNNING_COMMAND"
			done(nil, mode == "scrollback" and header or header .. "\n" .. id .. " terminal_0 nvim")
		elseif action.list_tabs then
			done(
				nil,
				vim.json.encode({ { tab_id = 1, other_focused_clients = mode == "shared" and { 1, 2 } or { id } } })
			)
		elseif action.list_panes then
			done(nil, vim.json.encode({ { id = 0, tab_id = 1, is_focused = true, is_fullscreen = mode == "zoom" } }))
		else
			assert(options.client_id == resolutions)
			if mode == "previous" then
				assert(action.focus_last_pane)
			else
				assert(action.move_focus.direction == require("zellij.protobuf").enum("Direction").DIRECTION_LEFT)
			end
			moves = moves + 1
			done(nil, "")
		end
	end
	local called = false
	client:move_focus(mode == "previous" and "previous" or "left", function(err)
		assert(not called and (err ~= nil) == (mode == "shared"), tostring(err))
		called = true
	end)
	assert(called and moves == ((mode == "shared" or mode == "changed" or mode == "zoom") and 0 or 1), mode)
	if mode == "loss" then
		assert(reads == 11 and resolutions == 2)
	end
	client:close()
end
for _, mode in ipairs({ "loss", "scrollback", "shared", "changed", "zoom", "previous" }) do
	check(mode)
end
