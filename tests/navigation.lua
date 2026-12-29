local wire = require("zellij.protobuf")
for _, mode in ipairs({ "left", "right", "up", "down", "previous", "unsent", "lost", "invalid" }) do
	local resolves, calls, replies = 0, 0, 0
	local client = assert(require("zellij").current({
		terminal_id = 0,
		resolve = function(_, done)
			resolves = resolves + 1
			local id = { "/test", 1, resolves }
			if done then
				done(id)
			else
				return id
			end
		end,
	}))
	local direction = (mode == "unsent" or mode == "lost") and "left" or mode
	function client:request(action, opts, done)
		calls = calls + 1
		assert(not opts.read_only and opts.terminal_id == 0)
		local msg = wire.decode("Action", wire.encode("Action", action)).focus_from_pane
		assert(msg.source_pane_id == 0)
		if direction == "previous" then
			assert(msg.direction == nil)
		else
			assert(msg.direction == wire.enum("Direction")["DIRECTION_" .. direction:upper()])
		end
		if mode == "unsent" and calls == 1 then
			done("stale", nil, nil, true, true)
		elseif mode == "lost" then
			done("lost", nil, nil, true)
		else
			done(nil, "")
		end
	end
	client:move_focus(direction, function(err)
		replies = replies + 1
		assert((err ~= nil) == (mode == "lost" or mode == "invalid"), tostring(err))
	end)
	assert(replies == 1 and calls == (mode == "invalid" and 0 or mode == "unsent" and 2 or 1), mode)
	assert(resolves == (mode == "unsent" and 2 or 1))
	client:close()
end
