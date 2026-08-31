-- =============================================================================
-- ZELLIJ.NVIM TEST SUITE
-- =============================================================================
-- This file contains tests for the zellij.nvim plugin using mini.test.
--
-- LUA CONCEPTS EXPLAINED:
-- -----------------------
-- 1. LOCAL VARIABLES
--    `local x = value` creates a variable scoped to the current block.
--    Unlike global variables, locals are faster and don't pollute the global namespace.
--
-- 2. MULTIPLE ASSIGNMENT
--    `local a, b = table.x, table.y` assigns multiple values in one statement.
--    This is idiomatic Lua for extracting multiple values from a table.
--
-- 3. ANONYMOUS FUNCTIONS
--    `function() ... end` creates an unnamed function (closure).
--    These are commonly used as callbacks or test definitions.
--
-- 4. TABLE AS NAMESPACE
--    `MiniTest.expect` is a table containing functions.
--    Lua uses tables as the foundation for modules, classes, and namespaces.
--
-- 5. METATABLES (used by mini.test internally)
--    Tables can have a "metatable" that defines special behaviors.
--    When you do `T['foo'] = function() end`, mini.test uses metatables
--    to track this as a test case, not just a table field.
-- =============================================================================

-- Import mini.test utilities
-- `new_set()` creates a test set (container for test cases)
-- `expect` contains assertion functions
-- `expect.equality` checks if two values are equal (deep comparison for tables)
local new_set = MiniTest.new_set
local expect, eq = MiniTest.expect, MiniTest.expect.equality

-- =============================================================================
-- CHILD NEOVIM PROCESS
-- =============================================================================
-- mini.test's killer feature: run tests in an isolated Neovim instance.
-- This prevents test pollution - each test gets a fresh Neovim state.
--
-- The child process is controlled via RPC (Remote Procedure Call):
-- - `child.lua([[code]])` executes Lua code in the child
-- - `child.lua_get([[expr]])` executes and returns the result
-- - `child.restart()` starts a fresh child process
-- - `child.stop()` terminates the child process
-- =============================================================================
local child = MiniTest.new_child_neovim()

-- =============================================================================
-- TEST SET DEFINITION
-- =============================================================================
-- `new_set()` creates the root test set. It accepts an options table:
--
-- HOOKS EXPLAINED:
-- - `pre_once`: Runs once before ALL tests in this set
-- - `post_once`: Runs once after ALL tests in this set
-- - `pre_case`: Runs before EACH test case
-- - `post_case`: Runs after EACH test case
--
-- This pattern is similar to:
-- - Jest: beforeAll/afterAll/beforeEach/afterEach
-- - RSpec: before(:all)/after(:all)/before(:each)/after(:each)
-- =============================================================================
local T = new_set({
	hooks = {
		-- Before each test: start a fresh child Neovim with our minimal config
		pre_case = function()
			child.restart({ "-u", "scripts/minimal_init.lua" })
			-- Load the zellij module in the child process
			-- The double brackets [[...]] are Lua's long string syntax (no escaping needed)
			child.lua([[Zellij = require('zellij')]])
			-- Set up common mocks for vim.system
			child.lua([[
        _G.captured_cmd = nil
        _G.notifications = {}
        vim.system = function(cmd, opts, callback)
          _G.captured_cmd = cmd
          if callback then
            callback({ code = 0, signal = 0, stdout = '', stderr = '' })
          end
          return {}
        end
        vim.notify = function(msg, level, opts)
          table.insert(_G.notifications, { msg = msg, level = level, opts = opts })
        end
      ]])
		end,
		-- After all tests complete: clean up the child process
		post_once = child.stop,
	},
})

-- =============================================================================
-- NESTED TEST SETS
-- =============================================================================
-- Test sets can be nested for better organization.
-- The string key becomes part of the test name in output.
--
-- SYNTAX: T['name'] = new_set()
-- This creates a sub-group. All tests inside inherit parent hooks.
-- =============================================================================
T["setup()"] = new_set()

-- =============================================================================
-- INDIVIDUAL TEST CASES
-- =============================================================================
-- A test is defined by assigning a function to a string key.
--
-- SYNTAX: T['group']['test name'] = function() ... end
--
-- If the function throws an error, the test fails.
-- If it completes without error, the test passes.
-- =============================================================================
T["setup()"]["returns module table"] = function()
	-- `child.lua_get()` executes Lua in child and returns the result
	-- `type()` is Lua's built-in type checking function
	local result = child.lua_get([[type(Zellij.setup)]])
	eq(result, "function")
end

T["setup()"]["can be called without arguments"] = function()
	-- Using expect.no_error to verify no exception is thrown
	-- The function wrapper is needed because expect.no_error takes a callable
	expect.no_error(function()
		child.lua([[Zellij.setup()]])
	end)
end

-- =============================================================================
-- NEW_PANE TESTS - Basic API
-- =============================================================================
T["new_pane()"] = new_set()

T["new_pane()"]["is a function"] = function()
	local result = child.lua_get([[type(Zellij.new_pane)]])
	eq(result, "function")
end

T["new_pane()"]["handles vim.system errors gracefully"] = function()
	-- Override vim.system to simulate an error
	child.lua([[
    vim.system = function()
      error('Simulated system call failure')
    end
  ]])

	-- Call new_pane - should not throw, should notify
	expect.no_error(function()
		child.lua([[Zellij.new_pane('echo test')]])
	end)

	-- Verify error notification was sent
	local notifications = child.lua_get([[_G.notifications]])
	eq(#notifications, 1)
	eq(notifications[1].level, vim.log.levels.ERROR)
end

T["new_pane()"]["accepts string argument (backwards compatible)"] = function()
	child.lua([[Zellij.new_pane('echo hello')]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Verify base command structure
	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "new-pane")
	eq(cmd[4], "--floating") -- Default for string input
	eq(cmd[5], "--")
	-- cmd[6] is the shell (from $SHELL)
	eq(cmd[7], "-c")
	eq(cmd[8], "echo hello")
end

-- =============================================================================
-- NEW_PANE TESTS - Options Table API
-- =============================================================================
T["new_pane() with options"] = new_set()

T["new_pane() with options"]["accepts options table with cmd"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "new-pane")
	eq(cmd[4], "--floating") -- Default is floating
end

T["new_pane() with options"]["respects floating = false"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test', floating = false })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT contain --floating
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)
end

T["new_pane() with options"]["respects direction option"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test', floating = false, direction = 'down' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --direction and its value
	local dir_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--direction" then
			dir_idx = i
		end
	end

	expect.no_equality(dir_idx, nil)
	eq(cmd[dir_idx + 1], "down")
end

T["new_pane() with options"]["respects cwd option"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'ls', cwd = '/tmp' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --cwd and its value
	local cwd_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--cwd" then
			cwd_idx = i
		end
	end

	expect.no_equality(cwd_idx, nil)
	eq(cmd[cwd_idx + 1], "/tmp")
end

T["new_pane() with options"]["respects name option"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test', name = 'Tests' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --name and its value
	local name_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--name" then
			name_idx = i
		end
	end

	expect.no_equality(name_idx, nil)
	eq(cmd[name_idx + 1], "Tests")
end

T["new_pane() with options"]["respects close_on_exit option"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test', close_on_exit = true })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Check for --close-on-exit flag
	local has_close = false
	for _, v in ipairs(cmd) do
		if v == "--close-on-exit" then
			has_close = true
		end
	end
	eq(has_close, true)
end

T["new_pane() with options"]["respects start_suspended option"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'npm test', start_suspended = true })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Check for --start-suspended flag
	local has_suspended = false
	for _, v in ipairs(cmd) do
		if v == "--start-suspended" then
			has_suspended = true
		end
	end
	eq(has_suspended, true)
end

T["new_pane() with options"]["creates pane without command when cmd is nil"] = function()
	child.lua([[Zellij.new_pane({ floating = true, name = 'Shell' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should have base command and --name, but no -- separator
	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "new-pane")

	-- Should NOT contain -- separator (no command to run)
	local has_separator = false
	for _, v in ipairs(cmd) do
		if v == "--" then
			has_separator = true
		end
	end
	eq(has_separator, false)
end

T["new_pane() with options"]["errors on invalid input type"] = function()
	expect.error(function()
		child.lua([[Zellij.new_pane(123)]])
	end)
end

-- =============================================================================
-- RESULT HANDLING & NOTIFICATIONS
-- =============================================================================
-- The result callback and notification helpers are internal as of v0.1.0, so
-- we exercise them through the public API by mocking vim.system to invoke its
-- callback with a chosen result.
-- =============================================================================

-- Build child-side code that makes vim.system call back with a given result.
local function mock_system_result(code, stdout, stderr)
	return string.format(
		[[
    vim.system = function(cmd, opts, callback)
      _G.captured_cmd = cmd
      if callback then
        callback({ code = %d, signal = 0, stdout = %q, stderr = %q })
      end
      return {}
    end
  ]],
		code,
		stdout or "",
		stderr or ""
	)
end

T["result handling"] = new_set()

T["result handling"]["does not notify on success by default"] = function()
	child.lua(mock_system_result(0))
	child.lua([[Zellij.new_pane('echo ok')]])

	eq(#child.lua_get([[_G.notifications]]), 0)
end

T["result handling"]["notifies on error (non-zero exit)"] = function()
	child.lua(mock_system_result(1, "", "boom"))
	child.lua([[Zellij.new_pane('false')]])

	local notifications = child.lua_get([[_G.notifications]])
	eq(#notifications, 1)
	eq(notifications[1].level, vim.log.levels.ERROR)
end

-- =============================================================================
-- ON_CREATED CALLBACK
-- =============================================================================
-- new_pane/run/edit report the created pane id (parsed from stdout) via the
-- on_created option, dispatched on the main loop with vim.schedule.
-- =============================================================================
T["on_created"] = new_set()

T["on_created"]["receives the created pane id"] = function()
	child.lua(mock_system_result(0, "terminal_7\n"))
	child.lua([[
    _G.created = 'UNSET'
    Zellij.new_pane({ cmd = 'ipython', on_created = function(id) _G.created = id end })
    vim.wait(50)
  ]])

	eq(child.lua_get([[_G.created]]), "terminal_7")
end

T["on_created"]["is not called when stdout has no id"] = function()
	child.lua(mock_system_result(0, "no id here"))
	child.lua([[
    _G.created = 'UNSET'
    Zellij.new_pane({ cmd = 'x', on_created = function(id) _G.created = id end })
    vim.wait(50)
  ]])

	eq(child.lua_get([[_G.created]]), "UNSET")
end

-- =============================================================================
-- CONFIGURATION TESTS
-- =============================================================================
-- Tests for the setup() configuration system.
-- These verify that user configuration is properly applied and merged.
-- =============================================================================
T["setup() configuration"] = new_set()

T["setup() configuration"]["provides default config values"] = function()
	child.lua([[Zellij.setup()]])

	local cfg = child.lua_get([[Zellij.get_config()]])

	-- Check default structure exists
	expect.no_equality(cfg.defaults, nil)
	expect.no_equality(cfg.notifications, nil)

	-- Check default values
	eq(cfg.defaults.floating, true)
	eq(cfg.defaults.close_on_exit, false)
	eq(cfg.defaults.start_suspended, false)
	eq(cfg.notifications.enabled, true)
	eq(cfg.notifications.on_success, false)
	eq(cfg.notifications.on_error, true)
end

T["setup() configuration"]["merges user config with defaults"] = function()
	child.lua([[
    Zellij.setup({
      shell = '/bin/zsh',
      defaults = {
        close_on_exit = true,
      },
    })
  ]])

	local cfg = child.lua_get([[Zellij.get_config()]])

	-- User-provided values
	eq(cfg.shell, "/bin/zsh")
	eq(cfg.defaults.close_on_exit, true)

	-- Default values preserved for unspecified options
	eq(cfg.defaults.floating, true)
	eq(cfg.defaults.start_suspended, false)
	eq(cfg.notifications.enabled, true)
end

T["setup() configuration"]["applies shell config to commands"] = function()
	child.lua([[
    Zellij.setup({ shell = '/bin/custom-shell' })
    Zellij.new_pane('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find the shell in the command (after --)
	local shell_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--" then
			shell_idx = i + 1
		end
	end

	expect.no_equality(shell_idx, nil)
	eq(cmd[shell_idx], "/bin/custom-shell")
end

T["setup() configuration"]["applies default floating setting"] = function()
	-- Configure defaults to non-floating
	child.lua([[
    Zellij.setup({ defaults = { floating = false } })
    Zellij.new_pane('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT contain --floating since default is now false
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)
end

T["setup() configuration"]["applies default close_on_exit setting"] = function()
	child.lua([[
    Zellij.setup({ defaults = { close_on_exit = true } })
    Zellij.new_pane('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should contain --close-on-exit since default is now true
	local has_close = false
	for _, v in ipairs(cmd) do
		if v == "--close-on-exit" then
			has_close = true
		end
	end
	eq(has_close, true)
end

T["setup() configuration"]["per-call options override defaults"] = function()
	-- Set default to floating
	child.lua([[
    Zellij.setup({ defaults = { floating = true } })
    -- But explicitly request non-floating for this call
    Zellij.new_pane({ cmd = 'echo test', floating = false })
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT contain --floating because per-call option overrides
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)
end

-- =============================================================================
-- NOTIFICATION CONFIGURATION TESTS
-- =============================================================================
T["notification configuration"] = new_set()

T["notification configuration"]["respects on_success = true"] = function()
	child.lua([[Zellij.setup({ notifications = { on_success = true } })]])
	child.lua(mock_system_result(0))
	child.lua([[Zellij.new_pane('echo ok')]])

	local notifications = child.lua_get([[_G.notifications]])
	eq(#notifications, 1)
	eq(notifications[1].level, vim.log.levels.INFO)
end

T["notification configuration"]["respects on_error = false"] = function()
	child.lua([[Zellij.setup({ notifications = { on_error = false } })]])
	child.lua(mock_system_result(1, "", "error"))
	child.lua([[Zellij.new_pane('false')]])

	eq(#child.lua_get([[_G.notifications]]), 0)
end

T["notification configuration"]["respects enabled = false"] = function()
	child.lua([[Zellij.setup({ notifications = { enabled = false, on_success = true, on_error = true } })]])
	child.lua(mock_system_result(0))
	child.lua([[Zellij.new_pane('echo ok')]])
	child.lua(mock_system_result(1, "", "error"))
	child.lua([[Zellij.new_pane('false')]])

	eq(#child.lua_get([[_G.notifications]]), 0) -- No notifications when disabled
end

-- =============================================================================
-- RUN() CONVENIENCE FUNCTION TESTS
-- =============================================================================
-- Tests for the run() alias function.
-- This is a thin wrapper around new_pane for cleaner command execution.
-- =============================================================================
T["run()"] = new_set()

T["run()"]["is a function"] = function()
	local result = child.lua_get([[type(Zellij.run)]])
	eq(result, "function")
end

T["run()"]["executes command in new pane"] = function()
	child.lua([[Zellij.run('npm test')]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "new-pane")
	-- Default is floating
	eq(cmd[4], "--floating")
	-- Should have -- separator and command
	local has_command = false
	for i, v in ipairs(cmd) do
		if v == "--" then
			-- Check the command is after the separator
			eq(cmd[i + 2], "-c")
			eq(cmd[i + 3], "npm test")
			has_command = true
		end
	end
	eq(has_command, true)
end

T["run()"]["accepts options as second argument"] = function()
	child.lua([[Zellij.run('cargo build', { close_on_exit = true, name = 'Build' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Check for --close-on-exit
	local has_close = false
	for _, v in ipairs(cmd) do
		if v == "--close-on-exit" then
			has_close = true
		end
	end
	eq(has_close, true)

	-- Check for --name
	local name_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--name" then
			name_idx = i
		end
	end
	expect.no_equality(name_idx, nil)
	eq(cmd[name_idx + 1], "Build")
end

T["run()"]["respects config defaults"] = function()
	child.lua([[
    Zellij.setup({ defaults = { floating = false, close_on_exit = true } })
    Zellij.run('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT have --floating (default is now false)
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)

	-- Should have --close-on-exit (default is now true)
	local has_close = false
	for _, v in ipairs(cmd) do
		if v == "--close-on-exit" then
			has_close = true
		end
	end
	eq(has_close, true)
end

-- =============================================================================
-- EDIT() FUNCTION TESTS
-- =============================================================================
-- Tests for the edit() function which opens files using zellij action edit.
-- =============================================================================
T["edit()"] = new_set()

T["edit()"]["is a function"] = function()
	local result = child.lua_get([[type(Zellij.edit)]])
	eq(result, "function")
end

T["edit()"]["opens file in new pane"] = function()
	child.lua([[Zellij.edit('/path/to/file.lua')]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "edit")
	-- Default is floating
	eq(cmd[4], "--floating")
	-- File path should be last
	eq(cmd[#cmd], "/path/to/file.lua")
end

T["edit()"]["respects floating = false"] = function()
	child.lua([[Zellij.edit('/path/to/file.lua', { floating = false })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT contain --floating
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)
end

T["edit()"]["respects direction option"] = function()
	child.lua([[Zellij.edit('/path/to/file.lua', { floating = false, direction = 'right' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --direction and its value
	local dir_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--direction" then
			dir_idx = i
		end
	end

	expect.no_equality(dir_idx, nil)
	eq(cmd[dir_idx + 1], "right")
end

T["edit()"]["respects line option"] = function()
	child.lua([[Zellij.edit('/path/to/file.lua', { line = 42 })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --line-number and its value
	local line_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--line-number" then
			line_idx = i
		end
	end

	expect.no_equality(line_idx, nil)
	eq(cmd[line_idx + 1], "42")
end

T["edit()"]["respects cwd option"] = function()
	child.lua([[Zellij.edit('file.lua', { cwd = '/project' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --cwd and its value
	local cwd_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--cwd" then
			cwd_idx = i
		end
	end

	expect.no_equality(cwd_idx, nil)
	eq(cmd[cwd_idx + 1], "/project")
end

T["edit()"]["respects config defaults for floating"] = function()
	child.lua([[
    Zellij.setup({ defaults = { floating = false } })
    Zellij.edit('/path/to/file.lua')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT have --floating (default is now false)
	local has_floating = false
	for _, v in ipairs(cmd) do
		if v == "--floating" then
			has_floating = true
		end
	end
	eq(has_floating, false)
end

-- =============================================================================
-- SESSION-AWARE COMMANDS TESTS
-- =============================================================================
-- Tests for session targeting across all functions.
-- Session flag appears before "action" subcommand in zellij CLI.
-- =============================================================================
T["session support"] = new_set()

T["session support"]["new_pane includes session from options"] = function()
	child.lua([[Zellij.new_pane({ cmd = 'echo test', session = 'my-project' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Session flag should be before "action"
	-- Expected: zellij --session my-project action new-pane ...
	eq(cmd[1], "zellij")
	eq(cmd[2], "--session")
	eq(cmd[3], "my-project")
	eq(cmd[4], "action")
	eq(cmd[5], "new-pane")
end

T["session support"]["new_pane uses config session as default"] = function()
	child.lua([[
    Zellij.setup({ session = 'default-session' })
    Zellij.new_pane('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[2], "--session")
	eq(cmd[3], "default-session")
end

T["session support"]["per-call session overrides config session"] = function()
	child.lua([[
    Zellij.setup({ session = 'config-session' })
    Zellij.new_pane({ cmd = 'echo test', session = 'override-session' })
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[2], "--session")
	eq(cmd[3], "override-session")
end

T["session support"]["run includes session from options"] = function()
	child.lua([[Zellij.run('npm test', { session = 'test-session' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[2], "--session")
	eq(cmd[3], "test-session")
end

T["session support"]["edit includes session from options"] = function()
	child.lua([[Zellij.edit('/path/to/file.lua', { session = 'docs-session' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "--session")
	eq(cmd[3], "docs-session")
	eq(cmd[4], "action")
	eq(cmd[5], "edit")
end

T["session support"]["no session flag when nil"] = function()
	child.lua([[
    Zellij.setup({ session = nil })
    Zellij.new_pane('echo test')
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Should NOT have --session flag
	local has_session = false
	for _, v in ipairs(cmd) do
		if v == "--session" then
			has_session = true
		end
	end
	eq(has_session, false)

	-- Should go directly to action
	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
end

-- =============================================================================
-- NEW_TAB() FUNCTION TESTS
-- =============================================================================
-- Tests for the new_tab() function which creates tabs with optional layouts.
-- =============================================================================
T["new_tab()"] = new_set()

T["new_tab()"]["is a function"] = function()
	local result = child.lua_get([[type(Zellij.new_tab)]])
	eq(result, "function")
end

T["new_tab()"]["creates basic tab without options"] = function()
	child.lua([[Zellij.new_tab()]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "new-tab")
end

T["new_tab()"]["respects layout option"] = function()
	child.lua([[Zellij.new_tab({ layout = '~/.config/zellij/layouts/dev.kdl' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --layout and its value
	local layout_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--layout" then
			layout_idx = i
		end
	end

	expect.no_equality(layout_idx, nil)
	eq(cmd[layout_idx + 1], "~/.config/zellij/layouts/dev.kdl")
end

T["new_tab()"]["respects name option"] = function()
	child.lua([[Zellij.new_tab({ name = 'Development' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --name and its value
	local name_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--name" then
			name_idx = i
		end
	end

	expect.no_equality(name_idx, nil)
	eq(cmd[name_idx + 1], "Development")
end

T["new_tab()"]["respects cwd option"] = function()
	child.lua([[Zellij.new_tab({ cwd = '/project' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Find --cwd and its value
	local cwd_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--cwd" then
			cwd_idx = i
		end
	end

	expect.no_equality(cwd_idx, nil)
	eq(cmd[cwd_idx + 1], "/project")
end

T["new_tab()"]["respects session option"] = function()
	child.lua([[Zellij.new_tab({ session = 'my-project' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	eq(cmd[1], "zellij")
	eq(cmd[2], "--session")
	eq(cmd[3], "my-project")
	eq(cmd[4], "action")
	eq(cmd[5], "new-tab")
end

T["new_tab()"]["supports all options together"] = function()
	child.lua([[
    Zellij.new_tab({
      layout = 'dev.kdl',
      name = 'Dev',
      cwd = '/project',
      session = 'work'
    })
  ]])

	local cmd = child.lua_get([[_G.captured_cmd]])

	-- Check session
	eq(cmd[2], "--session")
	eq(cmd[3], "work")

	-- Check layout
	local layout_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--layout" then
			layout_idx = i
		end
	end
	expect.no_equality(layout_idx, nil)
	eq(cmd[layout_idx + 1], "dev.kdl")

	-- Check name
	local name_idx = nil
	for i, v in ipairs(cmd) do
		if v == "--name" then
			name_idx = i
		end
	end
	expect.no_equality(name_idx, nil)
	eq(cmd[name_idx + 1], "Dev")
end

-- =============================================================================
-- VIM COMMANDS TESTS
-- =============================================================================
-- Tests for the user commands created by setup().
-- =============================================================================
T["vim commands"] = new_set()

T["vim commands"]["ZellijRun command exists after setup"] = function()
	child.lua([[Zellij.setup()]])

	local exists = child.lua_get([[vim.fn.exists(':ZellijRun') == 2]])
	eq(exists, true)
end

T["vim commands"]["ZellijEdit command exists after setup"] = function()
	child.lua([[Zellij.setup()]])

	local exists = child.lua_get([[vim.fn.exists(':ZellijEdit') == 2]])
	eq(exists, true)
end

T["vim commands"]["ZellijNewTab command exists after setup"] = function()
	child.lua([[Zellij.setup()]])

	local exists = child.lua_get([[vim.fn.exists(':ZellijNewTab') == 2]])
	eq(exists, true)
end

-- =============================================================================
-- WRITE PRIMITIVES TESTS
-- =============================================================================
-- write_chars/write target a pane by id (no focus change) and build
-- `zellij action write-chars|write -p <id> -- <args>`.
-- =============================================================================
T["write_chars()"] = new_set()

T["write_chars()"]["is a function"] = function()
	eq(child.lua_get([[type(Zellij.write_chars)]]), "function")
end

T["write_chars()"]["targets the pane by id"] = function()
	child.lua([[Zellij.write_chars('terminal_3', 'hello')]])

	local cmd = child.lua_get([[_G.captured_cmd]])
	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "write-chars")
	eq(cmd[4], "-p")
	eq(cmd[5], "terminal_3")
	eq(cmd[6], "--")
	eq(cmd[7], "hello")
end

T["write_chars()"]["includes session from options"] = function()
	child.lua([[Zellij.write_chars('terminal_3', 'hi', { session = 'work' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])
	eq(cmd[2], "--session")
	eq(cmd[3], "work")
	eq(cmd[4], "action")
	eq(cmd[5], "write-chars")
end

T["write()"] = new_set()

T["write()"]["is a function"] = function()
	eq(child.lua_get([[type(Zellij.write)]]), "function")
end

T["write()"]["writes a single byte value"] = function()
	child.lua([[Zellij.write('terminal_3', '13')]])

	local cmd = child.lua_get([[_G.captured_cmd]])
	eq(cmd[1], "zellij")
	eq(cmd[2], "action")
	eq(cmd[3], "write")
	eq(cmd[4], "-p")
	eq(cmd[5], "terminal_3")
	eq(cmd[6], "--")
	eq(cmd[7], "13")
end

T["write()"]["accepts a list of bytes"] = function()
	child.lua([[Zellij.write('terminal_3', { '27', '13' })]])

	local cmd = child.lua_get([[_G.captured_cmd]])
	eq(cmd[6], "--")
	eq(cmd[7], "27")
	eq(cmd[8], "13")
end

-- =============================================================================
-- RETURN THE TEST SET
-- =============================================================================
-- mini.test expects the test file to return the root test set.
-- This is how it discovers and runs all the tests defined above.
-- =============================================================================
return T
