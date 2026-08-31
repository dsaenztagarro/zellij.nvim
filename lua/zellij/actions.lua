-- =============================================================================
-- ZELLIJ.NVIM - ACTIONS
-- =============================================================================
-- The side-effecting layer: builds a command (via zellij.command) and runs it
-- asynchronously with vim.system(). Also owns result handling and the private
-- notification helpers.
--
-- NOTE (v0.1.0): the notification helpers and the result callback used to be
-- exported on the public module (`ok_notify`, `err_notify`, `_new_pane_callback`).
-- They are internal to this file now. Configure notifications through
-- `setup({ notifications = ... })` and read created pane ids through the
-- `on_created` option (see below) instead.
-- =============================================================================

local log = require("logger")
local config = require("zellij.config")
local command = require("zellij.command")

local M = {}

-- =============================================================================
-- NOTIFICATIONS (private)
-- =============================================================================

---Notify, honoring the notifications config gate.
---@param msg string
---@param level integer vim.log.levels.*
---@param title string
---@param gate "on_success"|"on_error"
local function notify(msg, level, title, gate)
	local c = config.get().notifications
	if c.enabled and c[gate] then
		vim.notify(msg, level, { title = title, timeout = 1000 })
	end
end

-- =============================================================================
-- RESULT HANDLING (private)
-- =============================================================================

---Handle a completed vim.system() result for a pane-creating action.
---
---On success it optionally reports the created pane id: Zellij prints the id
---(e.g. "terminal_3") to stdout, and we hand it to `opts.on_created`. The
---callback is dispatched with `vim.schedule` because a vim.system() callback
---runs in a fast event context where most `vim.*` calls are disallowed;
---scheduling moves it to the main loop so `on_created` can safely touch editor
---state.
---
---@param res {code: integer, signal: integer, stdout: string, stderr: string}
---@param opts? { on_created?: fun(pane_id: string) }
local function on_result(res, opts)
	log.trace("Zellij.on_result", res)

	if res.code == 0 then
		notify("Command completed successfully", vim.log.levels.INFO, "ZELLIJ", "on_success")

		if opts and opts.on_created and res.stdout then
			-- Pane ids look like "terminal_3" or "plugin_2".
			local pane_id = res.stdout:match("%a+_%d+")
			if pane_id then
				vim.schedule(function()
					opts.on_created(pane_id)
				end)
			end
		end
	else
		notify((res.stderr or "") .. " " .. tostring(res.code), vim.log.levels.ERROR, "Zellij cmd failed", "on_error")
	end
end

---Run an argv asynchronously, routing completion through on_result.
---@param cmd string[]
---@param opts table Normalized options (may carry on_created)
---@param fail_title string Notification title if the spawn itself throws
local function spawn(cmd, opts, fail_title)
	log.trace("Zellij spawn:", cmd)

	-- pcall guards against vim.system throwing synchronously (e.g. zellij missing).
	local ok, err = pcall(vim.system, cmd, { text = true }, function(res)
		on_result(res, opts)
	end)

	if not ok then
		log.trace("ERROR " .. err)
		local c = config.get().notifications
		if c.enabled and c.on_error then
			vim.notify("" .. err, vim.log.levels.ERROR, { title = fail_title })
		end
	end
end

-- =============================================================================
-- PANE / TAB ACTIONS
-- =============================================================================

---Create a new Zellij pane.
---@param opts string|ZellijNewPaneOpts Command string or options table
function M.new_pane(opts)
	local options = command.normalize_options(opts)
	spawn(command.build_new_pane_command(options), options, "Zellij action failed")
end

---Run a command in a new Zellij pane (convenience alias for new_pane).
---@param cmd string
---@param opts? ZellijRunOpts
function M.run(cmd, opts)
	-- Merge cmd into the options table, then delegate.
	local pane_opts = vim.tbl_extend("force", opts or {}, { cmd = cmd })
	M.new_pane(pane_opts)
end

---Open a file in a new Zellij pane using $EDITOR.
---@param file string
---@param opts? ZellijEditOpts
function M.edit(file, opts)
	opts = opts or {}
	local defaults = config.get().defaults
	local edit_opts = {
		floating = opts.floating == nil and defaults.floating or opts.floating,
		direction = opts.direction,
		line = opts.line,
		cwd = opts.cwd,
		session = opts.session,
		on_created = opts.on_created,
	}
	spawn(command.build_edit_command(file, edit_opts), edit_opts, "Zellij edit failed")
end

---Create a new Zellij tab, optionally with a layout.
---@param opts? ZellijNewTabOpts
function M.new_tab(opts)
	opts = opts or {}
	local tab_opts = {
		layout = opts.layout,
		layout_url = opts.layout_url,
		name = opts.name,
		cwd = opts.cwd,
		session = opts.session,
	}
	spawn(command.build_new_tab_command(tab_opts), tab_opts, "Zellij new-tab failed")
end

-- =============================================================================
-- WRITING TO A PANE
-- =============================================================================

---Run a write command and return its vim.system handle (for :wait() sequencing).
---@param cmd string[]
---@return vim.SystemObj|nil handle nil if the spawn threw
local function spawn_write(cmd)
	log.trace("Zellij write:", cmd)
	local ok, handle = pcall(vim.system, cmd, { text = true })
	if not ok then
		log.trace("ERROR " .. handle)
		local c = config.get().notifications
		if c.enabled and c.on_error then
			vim.notify("" .. handle, vim.log.levels.ERROR, { title = "Zellij write failed" })
		end
		return nil
	end
	return handle
end

---Write characters to a pane (`zellij action write-chars -p <pane_id>`).
---
---Targets the pane by id, so it does not move focus. Returns the vim.system
---handle; call `:wait()` on it if you need to order several writes.
---
---@param pane_id string Target pane id, e.g. "terminal_3"
---@param chars string Characters to write
---@param opts? ZellijWriteOpts
---@return vim.SystemObj|nil handle
function M.write_chars(pane_id, chars, opts)
	return spawn_write(command.build_write_command("write-chars", pane_id, { chars }, opts))
end

---Write raw bytes to a pane (`zellij action write -p <pane_id>`).
---
---Useful for control bytes, e.g. `write(id, "13")` sends a carriage return.
---
---@param pane_id string Target pane id, e.g. "terminal_3"
---@param bytes string|string[] Byte value(s) as strings, e.g. "13" or {"27","13"}
---@param opts? ZellijWriteOpts
---@return vim.SystemObj|nil handle
function M.write(pane_id, bytes, opts)
	local list = type(bytes) == "table" and bytes or { bytes }
	return spawn_write(command.build_write_command("write", pane_id, list, opts))
end

return M
