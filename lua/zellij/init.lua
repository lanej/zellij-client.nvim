local wire = require("zellij.protobuf")
local M = {}

---Create a client for a resolved socket identity: { path, device, inode }.
function M.new(identity, options)
	options = options or {}
	local path, device, inode = unpack(identity)
	local active, closed = {}, false
	local client = {}
	local generation = 0

	---Send one generated Action table without retrying it.
	---Options: terminal_id, client_id, expect_output, timeout_ms (default 2000).
	---The callback receives (error, output, response) on Neovim's main loop; returns a cancel function.
	function client:request(action, options, complete)
		assert(type(complete) == "function", "A Zellij response callback is required")
		options = options or {}
		local timeout = options.timeout_ms or 2000
		assert(type(timeout) == "number" and timeout > 0, "Zellij request timeout must be positive")
		local expect_output = options.expect_output
		local pipe, timer, finished = nil, nil, false
		local function finish(error, output, response, disconnected, unsent)
			if finished then
				return
			end
			finished = true
			if timer and not timer:is_closing() then
				timer:stop()
				timer:close()
			end
			if pipe then
				active[pipe] = nil
				pipe:read_stop()
				pipe:close()
			end
			vim.schedule(function()
				complete(error, output, response, disconnected, unsent)
			end)
		end
		local function cancel()
			finish("Zellij request cancelled; outcome may be unknown")
		end
		local stat = vim.uv.fs_lstat(path)
		if closed then
			finish("Zellij client is closed")
			return cancel
		end
		if not stat or stat.type ~= "socket" or stat.dev ~= device or stat.ino ~= inode then
			finish("Zellij session socket changed; reconnect before sending another request", nil, nil, true, true)
			return cancel
		end
		local encoded, frame = pcall(function()
			return wire.frame(wire.encode("ClientToServerMsg", {
				action = {
					action = action,
					terminal_id = options.terminal_id,
					client_id = options.client_id,
					is_cli_client = true,
				},
			}))
		end)
		if not encoded then
			finish("Invalid Zellij request: " .. tostring(frame))
			return cancel
		end
		pipe = vim.uv.new_pipe(false)
		active[pipe] = cancel
		local buffer = ""
		pipe:connect(path, function(error)
			if finished then
				return
			end
			if error then
				finish("Cannot connect to Zellij: " .. error, nil, nil, true, true)
				return
			end
			pipe:read_start(function(read_error, bytes)
				if finished then
					return
				end
				if read_error or not bytes then
					finish("Zellij connection was lost; request outcome may be unknown", nil, nil, true)
					return
				end
				local decoded, decode_error = pcall(function()
					buffer = buffer .. bytes
					while #buffer >= 4 do
						local size = wire.frame_size(buffer)
						if #buffer < size + 4 then
							return
						end
						local message = wire.decode("ServerToClientMsg", buffer:sub(5, size + 4))
						buffer = buffer:sub(size + 5)
						if message.log_error then
							finish(table.concat(message.log_error.lines or {}, "\n"), nil, message)
							return
						elseif message.log then
							finish(nil, table.concat(message.log.lines or {}, "\n"), message)
							return
						elseif message.unblock_input_thread and not expect_output then
							finish(nil, "", message)
							return
						elseif message.exit then
							finish(
								message.exit.payload or "Zellij closed the connection; request outcome may be unknown",
								nil,
								message
							)
							return
						end
					end
				end)
				if not decoded then
					finish("Invalid Zellij IPC response: " .. tostring(decode_error))
				end
			end)
			pipe:write(frame, function(write_error)
				if not finished and write_error then
					finish("Zellij request write failed: " .. write_error, nil, nil, true)
				end
			end)
		end)
		-- warning: A timeout cannot establish whether an action ran; never replay it.
		timer = vim.defer_fn(function()
			finish("Zellij request timed out; outcome may be unknown")
		end, timeout)
		return cancel
	end

	---Run a coroutine of reads followed by at most one mutation.
	---Restart only reads or operations known to have failed before write.
	function client:sequence(run, options, complete)
		local deadline = vim.uv.hrtime() + (options.timeout_ms or 2000) * 1000000
		local worker, version, retried, finished, timer
		local function remaining()
			return math.ceil((deadline - vim.uv.hrtime()) / 1000000)
		end
		local function finish(err)
			if finished then
				return
			end
			finished = true
			active[finish] = nil
			if timer and not timer:is_closing() then
				timer:close()
			end
			complete(err)
		end
		local step
		local function start()
			worker = coroutine.create(run)
			version = generation
			step()
		end
		local function refresh()
			retried = true
			local budget = remaining()
			if budget <= 0 then
				return finish("Zellij sequence timed out")
			end
			timer = vim.defer_fn(function()
				finish("Zellij resolution timed out")
			end, budget)
			active[finish] = function()
				finish("Zellij client is closed")
			end
			local function resolved(identity, err)
				if finished or not active[finish] then
					return
				end
				active[finish] = nil
				timer:close()
				timer = nil
				if not identity then
					return finish(err or "Cannot resolve Zellij session")
				end
				if version ~= generation or remaining() <= 0 then
					return finish("Zellij resolution expired")
				end
				if
					type(identity) ~= "table"
					or type(identity[1]) ~= "string"
					or type(identity[2]) ~= "number"
					or type(identity[3]) ~= "number"
				then
					return finish("Invalid Zellij socket identity")
				end
				path, device, inode = unpack(identity)
				generation = generation + 1
				start()
			end
			local ok, err = pcall(options.resolve, budget, resolved)
			if not ok then
				finish(tostring(err))
			end
		end
		step = function(output)
			if finished then
				return
			end
			if closed or version ~= generation then
				return finish("Zellij sequence superseded")
			end
			local ok, action, request = coroutine.resume(worker, output)
			if not ok then
				return finish(tostring(action))
			end
			if coroutine.status(worker) == "dead" then
				return finish()
			end
			local budget = remaining()
			if budget <= 0 then
				return finish("Zellij sequence timed out")
			end
			request = vim.tbl_extend("force", request or {}, { timeout_ms = budget })
			self:request(action, request, function(err, value, _, disconnected, unsent)
				if version ~= generation or closed then
					return finish(err or "Zellij sequence superseded")
				end
				if disconnected and (request.read_only or unsent) and not retried and options.resolve then
					refresh()
				elseif err or not request.read_only then
					finish(err)
				else
					step(value)
				end
			end)
		end
		start()
	end

	function client:move_focus(direction, complete)
		local pane = options.terminal_id
		if not pane then
			return complete("Missing Zellij terminal ID")
		end
		self:sequence(function()
			require("zellij.navigation")(pane, direction)
		end, { resolve = options.resolve, timeout_ms = options.timeout_ms }, complete)
	end

	---Cancel outstanding requests and prevent new ones.
	function client:close()
		closed = true
		while next(active) do
			local _, cancel = next(active)
			cancel()
		end
	end
	return client
end

function M.current(options)
	options = options or {}
	local pane = tonumber(options.terminal_id or vim.env.ZELLIJ_PANE_ID)
	if not pane or pane < 0 or pane % 1 ~= 0 then
		return nil, "Invalid Zellij terminal ID"
	end
	local resolve = options.resolve or require("zellij.session")
	local timeout = options.timeout_ms or 2000
	local identity, err = resolve(timeout)
	if not identity then
		return nil, err or "Cannot resolve Zellij session"
	end
	return M.new(identity, { terminal_id = pane, resolve = resolve, timeout_ms = timeout })
end

return M
