return {
	"mfussenegger/nvim-lint",
	event = "BufWritePost",
	dependencies = {
		"jay-babu/mason-null-ls.nvim",
		dependencies = {
			"williamboman/mason.nvim",
			"nvimtools/none-ls.nvim",
		},
	},
	config = function()
		vim.env.ESLINT_D_PPID = vim.fn.getpid()
		local lint = require("lint")
		local function get_linter(bufnr)
			local buf_name = vim.api.nvim_buf_get_name(bufnr)
			if buf_name == "" then
				return { "biome" }
			end

			local buf_dir = vim.fn.fnamemodify(buf_name, ":h")

			if
				vim.fs.find({
					".eslintrc",
					".islintrc.js",
					".eslintrc.cjs",
					".eslintrc.yaml",
					".eslintrc.yml",
					".eslintrc.json",
					"eslint.config.js",
				}, { path = buf_dir, upward = true, stop = vim.uv.os_homedir() })[1]
			then
				return { "eslint_d" }
			end
			if vim.fs.find({ "biome.json" }, { path = buf_dir, upward = true, stop = vim.uv.os_homedir() })[1] then
				return { "biome" }
			end
			-- Default to biome for single files
			return { "biome" }
		end

		lint.linters_by_ft = {
			rust = { "clippy" },
			go = { "golangcilint" },
			python = { "ruff" },
		}

		vim.api.nvim_create_autocmd({ "BufWritePost" }, {
			callback = function(args)
				local ft = vim.bo[args.buf].filetype
				if ft == "svelte" or ft == "javascript" or ft == "typescript" then
					lint.try_lint(get_linter(args.buf))
				else
					lint.try_lint()
				end
			end,
		})
	end,
}
