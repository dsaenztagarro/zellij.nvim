-- =============================================================================
-- ZELLIJ.NVIM - Neovim integration for the Zellij terminal multiplexer
-- =============================================================================
-- Public entry point. `require('zellij')` returns this table.
--
-- The implementation is split across sibling modules:
--   zellij.config   - configuration state and defaults
--   zellij.command  - pure argv builders (testable, no I/O)
--   zellij.actions  - the vim.system() layer (new_pane/run/edit/new_tab/write)
--
-- This file wires the public API and registers the :Zellij* user commands.
-- =============================================================================

local log = require("logger")
local config = require("zellij.config")
local actions = require("zellij.actions")

---@class Zellij
---@field setup fun(opts?: ZellijConfig): nil Configure the plugin and register commands
---@field new_pane fun(opts: string|ZellijNewPaneOpts): nil Create a new pane
---@field run fun(cmd: string, opts?: ZellijRunOpts): nil Run a command in a new pane
---@field edit fun(file: string, opts?: ZellijEditOpts): nil Open a file in a new pane with $EDITOR
---@field new_tab fun(opts?: ZellijNewTabOpts): nil Create a new tab (optionally with a layout)
---@field write_chars fun(pane_id: string, chars: string, opts?: ZellijWriteOpts): unknown Write characters to a pane
---@field write fun(pane_id: string, bytes: string|string[], opts?: ZellijWriteOpts): unknown Write raw bytes to a pane
---@field get_config fun(): ZellijConfig Get the current configuration
local M = {}

---Configure zellij.nvim and register its user commands.
---
---```lua
---require('zellij').setup({
---  shell = '/bin/zsh',
---  defaults = { floating = true, close_on_exit = true },
---  notifications = { on_success = true, on_error = true },
---})
---```
---
---@param opts? ZellijConfig
function M.setup(opts)
	config.setup(opts)
	log.trace("Zellij.setup config:", config.get())

	-- :ZellijRun <command>
	vim.api.nvim_create_user_command("ZellijRun", function(cmd_opts)
		if cmd_opts.args == "" then
			vim.notify("Usage: :ZellijRun <command>", vim.log.levels.WARN)
			return
		end
		actions.run(cmd_opts.args)
	end, { nargs = "+", desc = "Run command in new Zellij pane" })

	-- :ZellijEdit [file] (defaults to current file at the cursor line)
	vim.api.nvim_create_user_command("ZellijEdit", function(cmd_opts)
		local file = cmd_opts.args
		if file == "" then
			file = vim.fn.expand("%:p")
		else
			file = vim.fn.expand(file)
		end

		if file == "" then
			vim.notify("No file specified and no current file", vim.log.levels.WARN)
			return
		end

		actions.edit(file, { line = vim.fn.line(".") })
	end, { nargs = "?", complete = "file", desc = "Open file in new Zellij pane with $EDITOR" })

	-- :ZellijNewTab [layout]
	vim.api.nvim_create_user_command("ZellijNewTab", function(cmd_opts)
		local layout = cmd_opts.args ~= "" and cmd_opts.args or nil
		actions.new_tab({ layout = layout })
	end, { nargs = "?", complete = "file", desc = "Create new Zellij tab (optionally with layout)" })
end

-- Public API surface (delegates to the submodules).
M.get_config = config.get
M.new_pane = actions.new_pane
M.run = actions.run
M.edit = actions.edit
M.new_tab = actions.new_tab
M.write_chars = actions.write_chars
M.write = actions.write

return M
