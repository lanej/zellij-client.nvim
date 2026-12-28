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

return function(timeout, done)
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
