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
	-- Fixed size: files under /proc report st_size 0.
	local data = vim.uv.fs_read(fd, 65536, 0)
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

			entry.wins = windows_showing(buf)
			entries[#entries + 1] = entry
		end
	end

	return entries
end

-- Session options for saving: terminals are restored separately (via the
-- JSON list), so drop "terminal". Add "blank" so the empty buffers used as
-- stand-ins for terminal windows are still written, keeping window layout.
local function session_options_for_save()
	local kept = {}
	local has_blank = false
	for _, part in ipairs(vim.split(vim.o.sessionoptions, ",", { plain = true })) do
		if part == "blank" then
			has_blank = true
		end
		if part ~= "" and part ~= "terminal" then
			kept[#kept + 1] = part
		end
	end
	if not has_blank then
		kept[#kept + 1] = "blank"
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

		-- Computed before swapping terminal windows out: the saved window
		-- positions must describe the layout with the real terminals.
		local json = vim.json.encode(terminal_entries())

		if not opts.dry then
			local original = vim.o.sessionoptions
			local original_win = vim.api.nvim_get_current_win()
			-- Terminals are swapped for empty scratch buffers so mksession
			-- still writes their windows (it skips terminal windows when
			-- "terminal" is not in sessionoptions).
			local swapped = {}
			local scratch_bufs = {}
			local mksession_ok, mksession_err = pcall(function()
				for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
					for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
						local win_buf = vim.api.nvim_win_get_buf(win)
						if vim.bo[win_buf].buftype == "terminal" then
							local scratch = vim.api.nvim_create_buf(false, true)
							swapped[#swapped + 1] = { win = win, buf = win_buf }
							scratch_bufs[#scratch_bufs + 1] = scratch
							vim.api.nvim_win_set_buf(win, scratch)
						end
					end
				end
				vim.o.sessionoptions = session_options_for_save()
				vim.cmd("mksession! " .. vim.fn.fnameescape(base .. ".vim"))
			end)
			-- Undo the swaps no matter how mksession went.
			pcall(function()
				vim.o.sessionoptions = original
			end)
			for _, item in ipairs(swapped) do
				pcall(vim.api.nvim_win_set_buf, item.win, item.buf)
			end
			for _, scratch in ipairs(scratch_bufs) do
				pcall(vim.api.nvim_buf_delete, scratch, { force = true })
			end
			pcall(vim.api.nvim_set_current_win, original_win)
			if not mksession_ok then
				error(mksession_err)
			end
		end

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

				local first = wins[1]
				-- Only reuse the saved layout when it still exists; otherwise
				-- fall back to a window-less buffer so the terminal (and
				-- claude -c) is not lost.
				local placed = false
				if type(first) == "table" then
					local tab = first.tab
					local win = first.win
					placed = type(tab) == "number"
						and tab >= 1
						and tab <= vim.fn.tabpagenr("$")
						and type(win) == "number"
						and win >= 1
						and win <= vim.fn.tabpagewinnr(tab, "$")
				end

				if placed then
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
					-- Open it in a real (floating) window: TermOpen sets nonumber
					-- etc. per window, and nvim_buf_call's temporary window would
					-- lose them. A float leaves the split sizes alone.
					local float = vim.api.nvim_open_win(buf, true, {
						relative = "editor",
						row = 0,
						col = 0,
						width = vim.o.columns,
						height = math.max(1, vim.o.lines - 2),
					})
					local job_ok, result = pcall(vim.fn.jobstart, { vim.o.shell }, { term = true, cwd = cwd })
					vim.api.nvim_win_close(float, true)
					if not job_ok then
						error(result)
					end
					job = result
				end

				if not job or job <= 0 then
					error("jobstart failed")
				end
				if entry.claude then
					-- Start with a prompt so Claude runs one turn right away and
					-- re-arms its background watchers (god77-watch and any the
					-- project's CLAUDE.md adds); a bare claude -c stays idle until
					-- the next user message.
					vim.fn.chansend(
						job,
						"claude -c '再起動から戻った。CLAUDE.md に書かれた背後の見張り（god77-watch など）をすべて張り直して'\r"
					)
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
