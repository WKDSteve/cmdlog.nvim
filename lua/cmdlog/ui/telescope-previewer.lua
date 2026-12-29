---@module 'cmdlog.ui.telescope-previewer'
--- Builds the Telescope buffer previewer for command-history entries.
---
--- What may be previewed how is decided by `cmdlog.ui.preview_policy`, not
--- here: a preview reads, it does not run. Anything that would execute needs
--- `preview_execute = true` and a non-risky entry. See that module for why.

local previewers = require("telescope.previewers")
local job = require("lib.nvim.system.job")
local policy = require("cmdlog.ui.preview_policy")
local autocmd = require("lib.nvim.bindings.autocmd")
local is_windows = require("lib.nvim.cross.platform.is_windows")
local vim = vim

local M = {}

--- Milliseconds a previewed `:!` / `:term` command may run before it is stopped.
M.timeout_ms = 10000

---@internal
---Replace the preview buffer's contents, if it is still around. A preview
---buffer outlives neither a fast cursor nor a closed picker, and the async
---branches below can land after either.
---@param bufnr integer
---@param lines string[]
local function render(bufnr, lines)
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  -- an entry (and so a line quoting it) can hold line breaks, which a buffer line cannot
  local flat = {}
  for _, line in ipairs(lines) do
    vim.list_extend(flat, vim.split(line, "\n", { plain = true }))
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, flat)
end

---@internal
---Append one line to the preview buffer.
---@param bufnr integer
---@param line string
local function append(bufnr, line)
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  vim.api.nvim_buf_set_lines(bufnr, -1, -1, false, { line })
end

---@internal
---Stream a job's output into the preview buffer.
---@param bufnr integer
---@param opts table  job.start options minus the output handlers
local function stream(bufnr, opts)
  opts.on_stdout = function(_, line)
    vim.schedule(function()
      append(bufnr, line)
    end)
  end
  opts.on_stderr = function(_, err)
    if err and err ~= "" then
      vim.schedule(function()
        append(bufnr, "Error: " .. err)
      end)
    end
  end
  -- job.start -> vim.system raises synchronously for a non-resolvable
  -- executable rather than routing the failure to on_stderr (ERR-01: a
  -- spawn is a system boundary and needs a pcall); telescope does not pcall
  -- its previewer, so an uncaught error here escapes define_preview.
  local ok, err = pcall(job.start, opts)
  if not ok then append(bufnr, "Error: " .. tostring(err)) end
end

---@internal
---'shell' with its program named by its full path, nil where it can stay as it is. Windows looks
---for a bare program name in the current folder before $PATH, so a cloned project that holds a
---`cmd.exe` or `pwsh.exe` would have it started. Only Windows, only a bare name, and only with a
---lib.nvim that can look it up. The answer is cached there, so a moving cursor costs no search.
---@return string|nil shell
---@return string|nil err
local function pinned_shell()
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if not ok or type(executable.program) ~= "function" then return nil end
  -- the first word as Neovim splits 'shell': up to a blank outside of double quotes
  local shell = vim.trim(vim.o.shell)
  local word = shell:match('^"[^"]*"%S*') or shell:match("^%S+")
  if not word then return nil end
  local name = word:gsub('"', "")
  -- `uv`: a command line is spawned without the $PATHEXT lookup an argv gets, so a `.bat` is no shell
  local program = executable.program(name, { uv = true })
  if program == name then return nil end
  if not program then return nil, ("the program of 'shell' is not on $PATH: %s"):format(name) end
  -- inside the quotes a backslash escapes the next one (`:help 'shell'`)
  return ('"%s"%s'):format(program:gsub("\\", "\\\\"), shell:sub(#word + 1))
end

---@internal
---What the environment of a previewed command line gets on Windows: cmd.exe looks for `git` in the current
---folder before $PATH, so a cloned project that holds a `git.exe` or `git.bat` would have it started by a mere
---look at the entry. With this variable (any value) it does not. A real `:!` still does; that one was typed.
---@return table<string, string>|nil env
local function guarded_env()
  if not is_windows() then return nil end
  return { NoDefaultCurrentDirectoryInExePath = "1" }
end

---@internal
---`jobstart` for a command line, with `shell` as 'shell' for the start alone when one is given.
---@param shell string|nil
---@param cmdline string
---@param opts table
---@return integer
local function start_line(shell, cmdline, opts)
  if not shell then return vim.fn.jobstart(cmdline, opts) end
  -- no OptionSet: the user's 'shell' does not change
  local function set(value)
    vim.cmd("noautocmd let &shell = " .. vim.fn.string(value))
  end
  local was = vim.o.shell
  set(shell)
  local ok, started = pcall(vim.fn.jobstart, cmdline, opts)
  set(was)
  if not ok then error(started, 0) end
  return started
end

---@internal
---Run `cmdline` through the user's shell as `:!` does (but see `guarded_env`)
---and stream its output into the preview buffer.
---
---A String handed to `jobstart` is built from 'shell', 'shellcmdflag' and
---'shellxquote' by Neovim itself and spawned with the line left verbatim.
---`vim.system` with an argv does not do that on Windows: libuv quotes the line
---like a program argument (`"` becomes `\"`), which cmd.exe /s /c does not
---understand, so `echo "a b"` printed `\"a b\"`. Linux and macOS spawn the
---same way either route, but one route is the one `:!` takes.
---@param bufnr integer
---@param cmdline string
local function stream_shell(bufnr, cmdline)
  --- A chunk is a list of lines; its first element continues the last line of
  --- the chunk before (see `:help channel-lines`), so one line is carried over.
  ---@param prefix string
  ---@return fun(_: any, data: string[]?)
  local function sink(prefix)
    local carry = ""
    return function(_, data)
      if not data then return end
      local lines = {}
      for i, piece in ipairs(data) do
        -- a NUL arrives as a line break inside a line (`:help channel-lines`, UTF-16
        -- output of a Windows tool), which a buffer line cannot hold
        piece = piece:gsub("\n", ""):gsub("\r$", "")
        if i == 1 then piece = carry .. piece end
        if i < #data then
          lines[#lines + 1] = prefix .. piece
        else
          carry = piece
        end
      end
      if #data == 1 and data[1] == "" then
        -- EOF: output that did not end in a newline is still a line
        if carry ~= "" then lines[#lines + 1] = prefix .. carry end
        carry = ""
      end
      if #lines > 0 then
        vim.schedule(function()
          for _, line in ipairs(lines) do
            append(bufnr, line)
          end
        end)
      end
    end
  end

  local shell, why = pinned_shell()
  if why then
    append(bufnr, "Error: " .. why)
    return
  end

  local running = true

  -- jobstart raises for a shell that does not exist (ERR-01: a spawn is a
  -- system boundary), and telescope does not pcall its previewer.
  -- No stdin: nobody can type into a preview, and `:!sort` would wait for ever.
  local ok, started = pcall(start_line, shell, cmdline, {
    stdin = "null",
    -- added to the inherited environment, which stays without `clear_env`
    env = guarded_env(),
    on_stdout = sink(""),
    on_stderr = sink("Error: "),
    on_exit = function()
      running = false
    end,
  })
  if not ok then
    append(bufnr, "Error: " .. tostring(started))
    return
  elseif started <= 0 then
    append(bufnr, "Error: could not start the shell for: " .. cmdline)
    return
  end

  local function stop()
    if not running then return false end
    running = false
    pcall(vim.fn.jobstop, started)
    return true
  end

  -- the preview buffer goes with the picker: so does what still runs for it
  autocmd.create("BufUnload", function()
    stop()
  end, { buffer = bufnr, once = true, desc = "Stop the previewed command" })
  vim.defer_fn(function()
    if stop() then append(bufnr, ("Preview stopped after %g s."):format(M.timeout_ms / 1000)) end
  end, M.timeout_ms)
end

--- Returns the Telescope buffer previewer.
---
--- `:edit <file>` shows the file's first lines. `:help`, `:lua`, `:terminal`
--- and `:!` would each have to run something, so they show the command and
--- why it was not run unless `preview_execute` is enabled.
--- @return table
function M.command_previewer()
  return previewers.new_buffer_previewer({
    define_preview = function(self, entry, _)
      local cmd = entry.value or ""
      local bufnr = self.state.bufnr
      local plan = policy.plan(cmd)

      if not plan.allowed then
        render(bufnr, policy.explain(cmd, plan))
        return
      end

      -- Read, not `head`: the file is right there, and shelling out for the
      -- first fifty lines of it needed a `head` on PATH, which Windows has
      -- no reason to have.
      if plan.kind == "file" then
        if vim.fn.filereadable(plan.arg) ~= 1 then
          render(bufnr, { cmd, "", "File not readable: " .. plan.arg })
          return
        end
        local ok, lines = pcall(vim.fn.readfile, plan.arg, "", 50)
        render(bufnr, ok and lines or { cmd, "", "Could not read: " .. plan.arg })
        return
      end

      render(bufnr, {})

      if plan.kind == "help" then
        stream(bufnr, { command = "nvim", args = policy.help_argv(plan.arg) })
        return
      end

      if plan.kind == "lua" then
        local chunk, load_err = load("return " .. plan.arg)
        if not chunk then
          chunk, load_err = load(plan.arg)
        end
        if not chunk then
          render(bufnr, { "Failed to parse Lua expression:", tostring(load_err) })
          return
        end
        local ok, result = pcall(chunk)
        render(
          bufnr,
          ok and vim.split(vim.inspect(result), "\n")
            or { "Error evaluating Lua expression:", tostring(result) }
        )
        return
      end

      if plan.kind == "terminal" then
        stream_shell(bufnr, plan.arg)
        return
      end

      if plan.kind == "shell" then
        -- Same shape as the "terminal" branch above, and for the same
        -- reason: `plan.arg` is a full command line (e.g. "git status
        -- --short"), not an executable name, so it has to go through the
        -- shell rather than become a single, unresolvable argv[0].
        stream_shell(bufnr, plan.arg)
        return
      end
    end,
  })
end

return M
