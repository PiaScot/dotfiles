-- Let Claude Code's own "Transcript" history view be driven from Normal
-- mode inside a :terminal buffer (toggleterm included), not just from
-- Terminal-mode. Nothing is marked by hand: every key press that matters
-- checks whether a `claude` process is actually running as a child of the
-- terminal's job.
--
-- Background: a :terminal buffer's Terminal-mode forwards every keystroke
-- straight to the job, but Normal-mode is Neovim's own -- keys there are
-- interpreted by Neovim itself and never reach the job. Claude Code's
-- Transcript view (toggled with Ctrl-O) has its own scrolling keys
-- (j/k, Ctrl-b/Ctrl-f, Ctrl-u, g/G, space, q, Esc) that only work while
-- Terminal-mode is forwarding keys for real.
--
-- Usage:
--   <C-o>        if `claude` is a child of this terminal's job: toggle
--                Claude Code's Transcript view. Otherwise: Neovim's own
--                <C-o> (jumplist)
--   j/k, <C-b>/<C-f>, <C-u>, g/G, <Space>
--                scroll Transcript, only while it is open (i.e. after
--                <C-o> opened it); otherwise Neovim's normal motion
--   q/<Esc>      close Transcript
--   i/a          close Transcript (if open) and enter Terminal-mode,
--                exactly like Neovim's usual terminal-buffer i/a
--
-- Deliberately NOT touching <C-n>/<C-p> even though Transcript binds
-- them too (scroll:lineDown/lineUp) -- keymap.lua already uses those
-- globally for BufferNext/BufferPrevious and this must not shadow that.

local augroup = vim.api.nvim_create_augroup("ClaudeTranscriptNav", { clear = true })

-- key -> byte sequence sent to the job when Transcript is open
local FORWARD_KEYS = {
	["<C-b>"] = "\x02",
	["<C-f>"] = "\x06",
	["<C-u>"] = "\x15",
	["j"] = "j",
	["k"] = "k",
	["g"] = "g",
	["G"] = "G",
	["<Space>"] = " ",
}
-- keys that also close Transcript once forwarded (Claude Code's own exit keys)
local CLOSE_KEYS = { q = "q", ["<Esc>"] = "\x1b" }
-- keys that close Transcript (if open) and then behave exactly like
-- Neovim's normal terminal-buffer i/a -- i.e. enter Terminal-mode
local INSERT_KEYS = { "i", "a" }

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

local function trim(value)
	return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function setup(buf)
	local function job_id()
		return vim.b[buf].terminal_job_id
	end

	-- True when a `claude` process is a child of this terminal's job.
	local function claude_running()
		local pok, pid = pcall(function()
			return vim.fn.jobpid(job_id())
		end)
		if not pok or type(pid) ~= "number" or pid <= 0 then
			return false
		end
		local base = "/proc/" .. tostring(pid) .. "/task/" .. tostring(pid)
		local children = read_file(base .. "/children")
		if not children then
			return false
		end
		for child in children:gmatch("%S+") do
			local comm = read_file("/proc/" .. child .. "/comm")
			if comm and trim(comm) == "claude" then
				return true
			end
		end
		return false
	end

	local function fallback(lhs)
		local keys = vim.api.nvim_replace_termcodes(lhs, true, false, true)
		vim.api.nvim_feedkeys(keys, "n", false)
	end

	-- Toggle key: only acts when claude is running in this terminal;
	-- otherwise falls through to Neovim's native <C-o> (jumplist).
	vim.keymap.set("n", "<C-o>", function()
		local job = job_id()
		if job and claude_running() then
			vim.b[buf].claude_transcript_open = not vim.b[buf].claude_transcript_open
			vim.fn.chansend(job, "\x0f")
			return
		end
		if vim.b[buf].claude_transcript_open then
			vim.b[buf].claude_transcript_open = false
		end
		fallback("<C-o>")
	end, { buffer = buf, desc = "Claude: toggle Transcript" })

	for lhs, bytes in pairs(FORWARD_KEYS) do
		vim.keymap.set("n", lhs, function()
			local job = job_id()
			if not job or not vim.b[buf].claude_transcript_open then
				return fallback(lhs)
			end
			vim.fn.chansend(job, bytes)
		end, { buffer = buf, desc = "Claude Transcript scroll: " .. lhs })
	end

	for lhs, bytes in pairs(CLOSE_KEYS) do
		vim.keymap.set("n", lhs, function()
			local job = job_id()
			if job and vim.b[buf].claude_transcript_open then
				vim.b[buf].claude_transcript_open = false
				vim.fn.chansend(job, bytes)
			else
				fallback(lhs)
			end
		end, { buffer = buf, desc = "Claude Transcript exit: " .. lhs })
	end

	for _, lhs in ipairs(INSERT_KEYS) do
		vim.keymap.set("n", lhs, function()
			local job = job_id()
			if job and vim.b[buf].claude_transcript_open then
				vim.b[buf].claude_transcript_open = false
				vim.fn.chansend(job, "\x1b") -- close Transcript first
			end
			fallback(lhs) -- then Neovim's normal i/a: enter Terminal-mode
		end, { buffer = buf, desc = "Claude Transcript exit + insert: " .. lhs })
	end
end

vim.api.nvim_create_autocmd("TermOpen", {
	group = augroup,
	callback = function(ev)
		setup(ev.buf)
	end,
})
