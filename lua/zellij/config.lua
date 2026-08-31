-- =============================================================================
-- ZELLIJ.NVIM - CONFIGURATION MODULE
-- =============================================================================
-- Owns the plugin's configuration state and the defaults it merges over.
--
-- LUA PATTERN: State behind a module
-- The `config` table is a module-level `local`, private to this file. Other
-- modules never see it directly; they call `require('zellij.config').get()`.
-- Because `setup()` REASSIGNS `config`, callers must fetch it fresh each time
-- rather than caching the returned table, or they would read stale settings.
-- =============================================================================

local M = {}

-- =============================================================================
-- TYPE DEFINITIONS
-- =============================================================================

---@class ZellijPaneDefaults
---Default settings for new panes.
---@field floating boolean Whether panes are floating by default (default: true)
---@field close_on_exit boolean Close pane when command exits (default: false)
---@field start_suspended boolean Wait for keypress before running (default: false)

---@class ZellijNotificationConfig
---Configuration for notification behavior.
---@field enabled boolean Whether notifications are enabled at all (default: true)
---@field on_success boolean Show notification on successful commands (default: false)
---@field on_error boolean Show notification on errors (default: true)

---@class ZellijConfig
---Main configuration table for zellij.nvim.
---All fields are optional and have sensible defaults.
---
---@field shell? string Shell to use for commands (default: $SHELL or /bin/sh)
---@field session? string Default Zellij session to target (default: nil = current session)
---@field defaults? ZellijPaneDefaults Default pane settings
---@field notifications? ZellijNotificationConfig Notification settings

-- =============================================================================
-- DEFAULTS
-- =============================================================================

---@type ZellijConfig
local DEFAULT_CONFIG = {
	-- Shell defaults to environment variable, with fallback
	shell = nil, -- Will use os.getenv("SHELL") or "/bin/sh" at runtime

	-- Target session (nil = current session, or specify session name)
	session = nil,

	-- Default pane behavior
	defaults = {
		floating = true,
		close_on_exit = false,
		start_suspended = false,
	},

	-- Notification preferences
	notifications = {
		enabled = true,
		on_success = false, -- Silent success by default
		on_error = true, -- Show errors by default
	},
}

-- =============================================================================
-- STATE
-- =============================================================================

---@type ZellijConfig
local config = vim.deepcopy(DEFAULT_CONFIG)

-- =============================================================================
-- PUBLIC API
-- =============================================================================

---Return the active configuration table.
---
---Always call this at the point of use; do not cache the result, because
---`setup()` replaces the underlying table.
---
---@return ZellijConfig
function M.get()
	return config
end

---Merge user options over the defaults. Called by `require('zellij').setup()`.
---
---LUA PATTERN: Deep merge configuration
---`vim.tbl_deep_extend('force', a, b)` merges b into a recursively, with b
---winning on conflicts. We `vim.deepcopy` the defaults so DEFAULT_CONFIG is
---never mutated and repeated setup() calls start from a clean base.
---
---@param opts? ZellijConfig
function M.setup(opts)
	if opts then
		config = vim.tbl_deep_extend("force", vim.deepcopy(DEFAULT_CONFIG), opts)
	else
		config = vim.deepcopy(DEFAULT_CONFIG)
	end
end

return M
