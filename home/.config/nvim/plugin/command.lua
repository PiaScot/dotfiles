local cmd = vim.cmd

cmd([[command! Nvimrc :e ~/.config/nvim/init.lua]])
cmd([[command! Toml :e ~/.config/nvim/lua/plugins.lua]])

-- Save a file that needs root (/etc/... etc.) without :q-ing out of this
-- Neovim session (nvim itself never re-execs as root; the buffer's content
-- is piped through `sudo tee` instead). Prompts for the sudo password
-- inline in the command line.
cmd([[command! SudoWrite w !sudo tee % > /dev/null]])
cmd([[command! W SudoWrite]])
