-- =============================================================================
-- ZELLIJ.NVIM - COMMAND BUILDERS
-- =============================================================================
-- Pure functions that turn option tables into the argv arrays we hand to
-- vim.system(). They read configuration through `zellij.config`, but perform
-- no I/O themselves, which makes them easy to unit test (the test suite asserts
-- on the arrays these builders return).
-- =============================================================================

local config = require("zellij.config")

local M = {}

-- =============================================================================
-- OPTION TYPES
-- =============================================================================

---@class ZellijNewPaneOpts
---Options table for creating a new Zellij pane.
---@field cmd? string Shell command to execute in the pane
---@field floating? boolean Open as floating pane (uses config default if nil)
---@field direction? "right"|"down" Direction for tiled pane (ignored if floating)
---@field cwd? string Working directory for the pane
---@field name? string Name to assign to the pane
---@field close_on_exit? boolean Close pane when command exits (uses config default if nil)
---@field start_suspended? boolean Wait for keypress before running (uses config default if nil)
---@field session? string Target Zellij session (uses config default if nil)
---@field on_created? fun(pane_id: string) Called with the created pane id (e.g. "terminal_3")

---@class ZellijRunOpts
---Options for the run() convenience function (same as ZellijNewPaneOpts minus cmd).
---@field floating? boolean Open as floating pane (uses config default if nil)
---@field direction? "right"|"down" Direction for tiled pane (ignored if floating)
---@field cwd? string Working directory for the pane
---@field name? string Name to assign to the pane
---@field close_on_exit? boolean Close pane when command exits (uses config default if nil)
---@field start_suspended? boolean Wait for keypress before running (uses config default if nil)
---@field session? string Target Zellij session (uses config default if nil)
---@field on_created? fun(pane_id: string) Called with the created pane id

---@class ZellijEditOpts
---Options for the edit() function.
---@field floating? boolean Open as floating pane (uses config default if nil)
---@field direction? "right"|"down" Direction for tiled pane (ignored if floating)
---@field line? number Line number to jump to (uses --line-number)
---@field cwd? string Working directory for the editor
---@field session? string Target Zellij session (uses config default if nil)
---@field on_created? fun(pane_id: string) Called with the created pane id

---@class ZellijNewTabOpts
---Options for the new_tab() function.
---@field layout? string Path to a layout file (.kdl)
---@field layout_url? string URL to a layout file (v0.41+)
---@field name? string Name for the new tab
---@field cwd? string Working directory for the tab
---@field session? string Target Zellij session (uses config default if nil)

---@class ZellijWriteOpts
---Options for write_chars()/write().
---@field session? string Target Zellij session (uses config default if nil)

-- =============================================================================
-- SHELL / SESSION RESOLUTION
-- =============================================================================

---Get the shell to use for commands. Priority: config.shell > $SHELL > /bin/sh.
---@return string
local function get_shell()
	return config.get().shell or os.getenv("SHELL") or "/bin/sh"
end

---Cascading session default: per-call option, then config, then nil (current).
---@param opts_session? string
---@return string|nil
local function get_session(opts_session)
	return opts_session or config.get().session
end

-- =============================================================================
-- NORMALIZATION
-- =============================================================================

---Normalize user input (string command or options table) into an options table.
---
---LUA PATTERN: Function overloading via type checking
---Lua has no overloading, so we branch on `type(input)` at runtime. This lets
---both `new_pane('cmd')` and `new_pane({cmd='cmd'})` work.
---
---@param input string|ZellijNewPaneOpts
---@return ZellijNewPaneOpts
function M.normalize_options(input)
	local defaults = config.get().defaults

	if type(input) == "string" then
		-- Backwards-compatible string form: use config defaults for behavior.
		return {
			cmd = input,
			floating = defaults.floating,
			close_on_exit = defaults.close_on_exit,
			start_suspended = defaults.start_suspended,
			session = nil, -- get_session() applies the config fallback
		}
	elseif type(input) == "table" then
		-- LUA PATTERN: Nil-coalescing with config fallback
		-- `x == nil and default or x` handles `false` correctly (unlike `x or default`).
		return {
			cmd = input.cmd,
			floating = input.floating == nil and defaults.floating or input.floating,
			direction = input.direction,
			cwd = input.cwd,
			name = input.name,
			close_on_exit = input.close_on_exit == nil and defaults.close_on_exit or input.close_on_exit,
			start_suspended = input.start_suspended == nil and defaults.start_suspended or input.start_suspended,
			session = input.session,
			on_created = input.on_created,
		}
	else
		error("new_pane expects a string or options table, got " .. type(input))
	end
end

-- =============================================================================
-- BUILDERS
-- =============================================================================

---Build the argv for `zellij action new-pane`.
---@param opts ZellijNewPaneOpts
---@return string[]
function M.build_new_pane_command(opts)
	local cmd = { "zellij" }

	-- Session flag goes before the action subcommand.
	local session = get_session(opts.session)
	if session then
		table.insert(cmd, "--session")
		table.insert(cmd, session)
	end

	table.insert(cmd, "action")
	table.insert(cmd, "new-pane")

	if opts.floating then
		table.insert(cmd, "--floating")
	elseif opts.direction then
		table.insert(cmd, "--direction")
		table.insert(cmd, opts.direction)
	end

	if opts.cwd then
		table.insert(cmd, "--cwd")
		table.insert(cmd, opts.cwd)
	end

	if opts.name then
		table.insert(cmd, "--name")
		table.insert(cmd, opts.name)
	end

	if opts.close_on_exit then
		table.insert(cmd, "--close-on-exit")
	end

	if opts.start_suspended then
		table.insert(cmd, "--start-suspended")
	end

	-- The command to run goes after `--`, wrapped in the shell.
	if opts.cmd then
		table.insert(cmd, "--")
		table.insert(cmd, get_shell())
		table.insert(cmd, "-c")
		table.insert(cmd, opts.cmd)
	end

	return cmd
end

---Build the argv for `zellij action edit`.
---@param file string
---@param opts ZellijEditOpts
---@return string[]
function M.build_edit_command(file, opts)
	local cmd = { "zellij" }

	local session = get_session(opts.session)
	if session then
		table.insert(cmd, "--session")
		table.insert(cmd, session)
	end

	table.insert(cmd, "action")
	table.insert(cmd, "edit")

	if opts.floating then
		table.insert(cmd, "--floating")
	elseif opts.direction then
		table.insert(cmd, "--direction")
		table.insert(cmd, opts.direction)
	end

	if opts.cwd then
		table.insert(cmd, "--cwd")
		table.insert(cmd, opts.cwd)
	end

	if opts.line then
		table.insert(cmd, "--line-number")
		table.insert(cmd, tostring(opts.line))
	end

	table.insert(cmd, file)

	return cmd
end

---Build the argv for `zellij action new-tab`.
---@param opts ZellijNewTabOpts
---@return string[]
function M.build_new_tab_command(opts)
	local cmd = { "zellij" }

	local session = get_session(opts.session)
	if session then
		table.insert(cmd, "--session")
		table.insert(cmd, session)
	end

	table.insert(cmd, "action")
	table.insert(cmd, "new-tab")

	if opts.layout then
		table.insert(cmd, "--layout")
		table.insert(cmd, opts.layout)
	elseif opts.layout_url then
		table.insert(cmd, "--layout")
		table.insert(cmd, opts.layout_url)
	end

	if opts.name then
		table.insert(cmd, "--name")
		table.insert(cmd, opts.name)
	end

	if opts.cwd then
		table.insert(cmd, "--cwd")
		table.insert(cmd, opts.cwd)
	end

	return cmd
end

---Build the argv for `zellij action write-chars` / `write`, targeting a pane.
---
---A `--` separates the option flags from the positional arguments, so payloads
---that start with `-` (or contain ESC/newlines) are passed through untouched.
---
---@param action "write-chars"|"write"
---@param pane_id string Target pane id, e.g. "terminal_3"
---@param args string[] Positional args: the chars (write-chars) or byte values (write)
---@param opts? ZellijWriteOpts
---@return string[]
function M.build_write_command(action, pane_id, args, opts)
	opts = opts or {}
	local cmd = { "zellij" }

	local session = get_session(opts.session)
	if session then
		table.insert(cmd, "--session")
		table.insert(cmd, session)
	end

	table.insert(cmd, "action")
	table.insert(cmd, action)
	table.insert(cmd, "-p")
	table.insert(cmd, pane_id)
	table.insert(cmd, "--")

	for _, a in ipairs(args) do
		table.insert(cmd, a)
	end

	return cmd
end

return M
