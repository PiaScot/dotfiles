-- Save/restore the parts of a Neovim session that tmux cannot reproduce:
-- the session file itself and the :terminal buffers (with their cwd and
-- whether Claude Code was running in them). This module is called from
-- reboot-session through:
--   nvim --headless --server <sock> --remote-expr 'luaeval(...)'

local M = {}

local function read_file(path)
	local fd = vim.uv.fs_open(path, "r", 438)
	if not fd then
		return nil
	end
	local stat = vim.uv.fs_fstat(fd)
	local data = nil
	if stat then
		data = vim.uv.fs_read(fd, stat.size, 0)
	end
	vim.uv.fs_close(fd)
	return data
end

local function cwd_of(pid)
	if not pid then
		return nil
	end
	local ok, target = pcall(vim.uv.fs_readlink, "/proc/" .. tostring(pid) .. "/cwd")
	if ok and type(target) == "string" and target ~= "" then
		return target
	end
	return nil
end

local function trim(value)
	return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function claude_of(pid)
	if not pid then
		return false, nil
	end
	local base = "/proc/" .. tostring(pid) .. "/task/" .. tostring(pid)
	local children = read_file(base .. "/children")
	if not children then
		return false, nil
	end
	for child in children:gmatch("%d+") do
		local comm = read_file("/proc/" .. child .. "/comm")
		if comm and trim(comm) == "claude" then
			return true, cwd_of(child)
		end
	end
	return false, nil
end

local function windows_showing(buf)
	local wins = {}
	local ok, tabs = pcall(vim.api.nvim_list_tabpages)
	if not ok then
		return wins
	end
	for _, tab in ipairs(tabs) do
		local tab_ok, tab_wins = pcall(vim.api.nvim_tabpage_list_wins, tab)
		if tab_ok then
			for _, win in ipairs(tab_wins) do
				local wok, win_buf = pcall(vim.api.nvim_win_get_buf, win)
				if wok and win_buf == buf then
					local pok, pos = pcall(vim.fn.win_id2tabwin, win)
					if
						pok
						and type(pos) == "table"
						and pos[1]
						and pos[2]
						and pos[1] > 0
						and pos[2] > 0
					then
						wins[#wins + 1] = { tab = pos[1], win = pos[2] }
					end
				end
			end
		end
	end
	return wins
end

local function terminal_entries()
	local entries = {}
	local ok, bufs = pcall(vim.api.nvim_list_bufs)
	if not ok then
		return entries
	end

	for _, buf in ipairs(bufs) do
		local is_terminal = false
		pcall(function()
			is_terminal = vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal"
		end)
		if is_terminal then
			local entry = {
				shell_cwd = vim.fn.getcwd(),
				claude = false,
				claude_cwd = vim.NIL,
				is_claude_terminal = false,
				wins = {},
			}

			local job = nil
			pcall(function()
				job = vim.b[buf].terminal_job_id
			end)
			local pid = nil
			if job then
				local pok, job_pid = pcall(vim.fn.jobpid, job)
				if pok and job_pid and job_pid > 0 then
					pid = job_pid
				end
			end

			local shell_cwd = cwd_of(pid)
			if shell_cwd then
				entry.shell_cwd = shell_cwd
			end

			if pid then
				local cok, running, claude_cwd = pcall(claude_of, pid)
				if cok then
					entry.claude = running and true or false
					if claude_cwd then
						entry.claude_cwd = claude_cwd
					end
				end
			end

			pcall(function()
				entry.is_claude_terminal = vim.b[buf].is_claude_terminal == true
			end)
			entry.wins = windows_showing(buf)
			entries[#entries + 1] = entry
		end
	end

	return entries
end

local function sessionoptions_without_terminal()
	local kept = {}
	for _, part in ipairs(vim.split(vim.o.sessionoptions, ",", { plain = true })) do
		if part ~= "" and part ~= "terminal" then
			kept[#kept + 1] = part
		end
	end
	return table.concat(kept, ",")
end

local function getcwd_fallback()
	local ok, cwd = pcall(vim.fn.getcwd)
	if ok and type(cwd) == "string" and cwd ~= "" then
		return cwd
	end
	return vim.uv.cwd() or "/"
end

local function dir_exists(path)
	if type(path) ~= "string" or path == "" then
		return false
	end
	local stat = vim.uv.fs_stat(path)
	return stat ~= nil and stat.type == "directory"
end

-- Save the session and terminal list, returning the terminal list as a JSON
-- string (that return value becomes --remote-expr's output). opts.dry skips
-- writing anything. This function never raises: errors are returned as
-- {"error": "..."} JSON.
function M.save(base, opts)
	opts = opts or {}
	local ok, result = pcall(function()
		if type(base) ~= "string" or base == "" then
			error("missing base path")
		end

		if not opts.dry then
			local original = vim.o.sessionoptions
			local mksession_ok, mksession_err = pcall(function()
				vim.o.sessionoptions = sessionoptions_without_terminal()
				vim.cmd("mksession! " .. vim.fn.fnameescape(base .. ".vim"))
			end)
			pcall(function()
				vim.o.sessionoptions = original
			end)
			if not mksession_ok then
				error(mksession_err)
			end
		end

		local json = vim.json.encode(terminal_entries())
		if not opts.dry then
			local write_ok, write_err = pcall(function()
				vim.fn.mkdir(vim.fn.fnamemodify(base .. ".json", ":h"), "p")
				vim.fn.writefile({ json }, base .. ".json")
			end)
			if not write_ok then
				error(write_err)
			end
		end
		return json
	end)

	if ok then
		return result
	end
	local encode_ok, encoded = pcall(vim.json.encode, { error = tostring(result) })
	if encode_ok then
		return encoded
	end
	return '{"error":"unknown"}'
end

-- Recreate the terminals described by json_path. A terminal that cannot be
-- restored is reported with vim.notify and skipped.
function M.restore(json_path)
	local ok, err = pcall(function()
		local raw = vim.fn.readfile(json_path)
		local data = vim.json.decode(table.concat(raw, "\n"))
		if type(data) ~= "table" then
			error("invalid terminal list")
		end

		for _, entry in ipairs(data) do
			local entry_ok, entry_err = pcall(function()
				local cwd = entry.shell_cwd
				if entry.claude and type(entry.claude_cwd) == "string" then
					cwd = entry.claude_cwd
				end
				if not dir_exists(cwd) then
					cwd = getcwd_fallback()
				end

				local wins = type(entry.wins) == "table" and entry.wins or {}
				local job = nil
				local buf = nil

				if #wins > 0 then
					local first = wins[1]
					vim.cmd.tabnext(first.tab)
					vim.cmd(first.win .. "wincmd w")
					vim.cmd.enew()
					job = vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = cwd })
					buf = vim.api.nvim_get_current_buf()

					for i = 2, #wins do
						local w = wins[i]
						local winid = vim.fn.win_getid(w.win, w.tab)
						if winid and winid > 0 then
							vim.api.nvim_win_set_buf(winid, buf)
						end
					end
				else
					buf = vim.api.nvim_create_buf(true, false)
					vim.api.nvim_buf_call(buf, function()
						job = vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = cwd })
					end)
				end

				if not job or job <= 0 then
					error("jobstart failed")
				end
				if entry.claude then
					vim.fn.chansend(job, "claude -c\r")
				end
				if entry.claude or entry.is_claude_terminal then
					vim.b[buf].is_claude_terminal = true
				end
			end)

			if not entry_ok then
				vim.notify(
					"reboot_session: 端末を復元できない: " .. tostring(entry_err),
					vim.log.levels.WARN
				)
			end
		end

		pcall(function()
			vim.cmd.tabnext(1)
			vim.cmd("1wincmd w")
		end)
	end)

	if not ok then
		vim.notify("reboot_session: 復元に失敗: " .. tostring(err), vim.log.levels.WARN)
	end
end

return M
