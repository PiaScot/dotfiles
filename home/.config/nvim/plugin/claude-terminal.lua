-- Let Claude Code's own "Transcript" history view be driven from Normal
-- mode inside a :terminal buffer (toggleterm included), not just from
-- Terminal-mode -- but ONLY in terminal panes explicitly marked as
-- running Claude Code. Every other terminal pane (test runners, plain
-- shells, ...) is left completely untouched: none of this ever sends a
-- byte to their job.
--
-- Background: a :terminal buffer's Terminal-mode forwards every keystroke
-- straight to the job, but Normal-mode is Neovim's own -- keys there are
-- interpreted by Neovim itself and never reach the job. Claude Code's
-- Transcript view (toggled with Ctrl-O) has its own scrolling keys
-- (j/k, Ctrl-b/Ctrl-f, Ctrl-u, g/G, space, q, Esc) that only work while
-- Terminal-mode is forwarding keys for real. There is no reliable way to
-- auto-detect "this pane is running claude" from Neovim's side (the job
-- is usually a shell that the user then runs `claude` inside by hand),
-- so the pane has to be marked by hand once -- <leader>ct below.
--
-- Usage:
--   <leader>ct   toggle "this terminal pane is a Claude Code pane" on/off
--                (buffer-local; shows a notification either way)
--   (only in a pane marked on:)
--   <C-o>        toggle Claude Code's Transcript view
--   j/k, <C-b>/<C-f>, <C-u>, g/G, <Space>
--                scroll Transcript once it's open; the first press
--                auto-opens it too, no need to press <C-o> first
--   q/<Esc>      close Transcript
--   i/a          close Transcript (if open) and enter Terminal-mode,
--                exactly like Neovim's usual terminal-buffer i/a
--
-- Toggle a marked pane off (<leader>ct again) whenever you want plain
-- Neovim Normal-mode back in it -- e.g. to visually select and yank text
-- that's currently on screen (only what's on screen can ever be
-- selected this way; see the caveat below).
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

local function setup(buf)
	local function job_id()
		return vim.b[buf].terminal_job_id
	end

	local function active()
		return vim.b[buf].is_claude_terminal == true
	end

	local function fallback(lhs)
		local keys = vim.api.nvim_replace_termcodes(lhs, true, false, true)
		vim.api.nvim_feedkeys(keys, "n", false)
	end

	vim.keymap.set("n", "<leader>ct", function()
		local on = not active()
		vim.b[buf].is_claude_terminal = on
		if not on then
			vim.b[buf].claude_transcript_open = false
		end
		vim.notify(
			"claude-terminal: " .. (on and "ON (this pane)" or "off (this pane)"),
			vim.log.levels.INFO
		)
	end, { buffer = buf, desc = "Toggle this pane as a Claude Code terminal" })

	-- Toggle key: only acts when this pane is marked active; otherwise
	-- falls through to Neovim's native <C-o> (jumplist).
	vim.keymap.set("n", "<C-o>", function()
		local job = job_id()
		if not active() or not job then
			return fallback("<C-o>")
		end
		vim.b[buf].claude_transcript_open = not vim.b[buf].claude_transcript_open
		vim.fn.chansend(job, "\x0f")
	end, { buffer = buf, desc = "Claude: toggle Transcript" })

	for lhs, bytes in pairs(FORWARD_KEYS) do
		vim.keymap.set("n", lhs, function()
			local job = job_id()
			if not active() or not job then
				return fallback(lhs)
			end
			if not vim.b[buf].claude_transcript_open then
				-- First scroll key: open Transcript, then still send the
				-- key itself so the very first press already scrolls.
				vim.b[buf].claude_transcript_open = true
				vim.fn.chansend(job, "\x0f")
			end
			vim.fn.chansend(job, bytes)
		end, { buffer = buf, desc = "Claude Transcript scroll: " .. lhs })
	end

	for lhs, bytes in pairs(CLOSE_KEYS) do
		vim.keymap.set("n", lhs, function()
			local job = job_id()
			if active() and job and vim.b[buf].claude_transcript_open then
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
			if active() and job and vim.b[buf].claude_transcript_open then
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
