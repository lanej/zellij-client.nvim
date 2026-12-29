local command = { "zellij-context", "socket" }

local function decode(result)
	local ok, identity = pcall(vim.json.decode, result.stdout or "")
	if
		result.code ~= 0
		or not ok
		or type(identity) ~= "table"
		or type(identity[1]) ~= "string"
		or type(identity[2]) ~= "number"
		or type(identity[3]) ~= "number"
	then
		local message = vim.trim(result.stderr or "")
		return nil, message ~= "" and message or "Cannot resolve Zellij session socket"
	end
	return identity
end

local function from_env(path, id)
	if not path or not id or path:sub(1, 1) ~= "/" or path:match("([^/]+)$") ~= id then
		return nil, "Invalid ZELLIJ_SOCKET_PATH or ZELLIJ_SESSION_ID"
	end
	local stat = vim.uv.fs_lstat(path)
	if not stat or stat.type ~= "socket" or stat.uid ~= vim.uv.getuid() then
		return nil, "Zellij socket missing or not owned by the current user"
	end
	return { path, stat.dev, stat.ino }
end

return function(timeout, done)
	local path, id = vim.env.ZELLIJ_SOCKET_PATH, vim.env.ZELLIJ_SESSION_ID
	if path or id then
		if done then
			return done(from_env(path, id))
		end
		return from_env(path, id)
	end
	-- Compatibility with servers predating the pane environment exports.
	if not done then
		local ok, result = pcall(function()
			return vim.system(command, { text = true, timeout = timeout }):wait()
		end)
		if not ok then
			return nil, "Cannot resolve Zellij session socket: " .. tostring(result)
		end
		return decode(result)
	end
	local ok, err = pcall(vim.system, command, { text = true, timeout = timeout }, function(result)
		vim.schedule(function()
			done(decode(result))
		end)
	end)
	if not ok then
		done(nil, "Cannot resolve Zellij session socket: " .. tostring(err))
	end
end
