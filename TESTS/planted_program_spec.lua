-- TESTS/planted_program_spec.lua — a `:!` or `:term` preview (preview_execute) never starts a shell of the
-- current folder: Windows looks for a bare program name there before $PATH, and a cloned project can bring its
-- own `cmd.exe`. Elsewhere Windows is simulated (the system name, a $PATH entry with backslashes).
-- No process is started: jobstart is a stand-in that notes 'shell' as it is at the start.

return function(H)
  local LIB, IS_WINDOWS = "lib.nvim.cross.executable", "lib.nvim.cross.platform.is_windows"
  local uv = vim.uv
  local config = require("cmdlog.config")
  local real_windows = vim.fn.has("win32") == 1
  local saved = {
    execute = config.options.preview_execute,
    previewers = package.loaded["telescope.previewers"],
    module = package.loaded["cmdlog.ui.telescope-previewer"],
    lib = package.loaded[LIB],
    is_windows = package.loaded[IS_WINDOWS],
    jobstart = vim.fn.jobstart,
    uname = uv.os_uname,
    stat = uv.fs_stat,
    shell = vim.o.shell,
    path = vim.env.PATH,
    pathext = vim.env.PATHEXT,
    cwd = vim.fn.getcwd(),
  }

  local root = vim.fn.tempname()
  vim.fn.mkdir(root .. "/project", "p")
  root = vim.fs.normalize(assert(uv.fs_realpath(root)))
  -- the blank is on purpose: `C:\Program Files` has one
  local project, bin = root .. "/project", root .. "/of path"
  if real_windows then vim.fn.mkdir(bin, "p") end
  -- The lookup joins folder and name with a backslash, which is part of a file name elsewhere.
  -- Two slashes in front are an absolute folder to it, and the same as one to Linux and macOS.
  local entry = real_windows and bin:gsub("/", "\\") or ("/" .. bin)
  local function plant(name)
    vim.fn.writefile({}, project .. "/" .. name)
  end
  local function install(name)
    vim.fn.writefile({}, real_windows and (bin .. "/" .. name) or (bin .. "\\" .. name))
    return entry .. "\\" .. name
  end

  local ran, problem = xpcall(function()
    package.loaded["telescope.previewers"] = {
      new_buffer_previewer = function(spec)
        return spec
      end,
    }
    config.options.preview_execute = true
    if not real_windows then
      uv.os_uname = function()
        return { sysname = "Windows_NT", release = "10.0", version = "", machine = "x86_64" }
      end
      package.loaded[IS_WINDOWS] = function()
        return true
      end
    end
    package.loaded[LIB] = nil
    local lib = require(LIB)
    H.ok(type(lib.program) == "function", "this lib.nvim resolves a program")
    package.loaded["cmdlog.ui.telescope-previewer"] = nil
    local previewer = require("cmdlog.ui.telescope-previewer").command_previewer()

    ---@type { shell: string, cmdline: any, opts: table }[]
    local starts = {}
    local fails
    vim.fn.jobstart = function(cmdline, opts)
      starts[#starts + 1] = { shell = vim.o.shell, cmdline = cmdline, opts = opts }
      if fails then error(fails) end
      return 7
    end

    ---@param value string  'shell'
    ---@param entry_line? string
    ---@return { shell: string, cmdline: any, opts: table }|nil start
    ---@return string text  the preview
    local function preview(value, entry_line)
      starts = {}
      vim.o.shell = value
      local bufnr = vim.api.nvim_create_buf(false, true)
      previewer.define_preview(
        { state = { bufnr = bufnr } },
        { value = entry_line or "!git status" },
        nil
      )
      local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
      vim.api.nvim_buf_delete(bufnr, { force = true })
      H.eq(vim.o.shell, value, "'shell' is the user's again: " .. value)
      return starts[1], text
    end

    ---`path` as it has to stand in 'shell'
    local function quoted(path)
      return '"' .. path:gsub("\\", "\\\\") .. '"'
    end

    for _, name in ipairs({ "cmd.exe", "pwsh.exe", "only-here.exe" }) do
      plant(name)
    end
    local cmd, pwsh = install("cmd.exe"), install("pwsh.exe")
    vim.env.PATHEXT = ".BAT;.COM;.EXE;.CMD"
    -- the relative entry is the current folder once more
    vim.env.PATH = ".;" .. entry
    vim.api.nvim_set_current_dir(project)

    local start = preview("cmd.exe")
    H.eq(start and start.shell, quoted(cmd), "the cmd.exe of $PATH, not the planted one")
    H.eq(start and start.cmdline, "git status", "the line is handed over whole")
    -- cmd.exe itself would take the `git` of the current folder; the rest of the environment stays (no clear_env)
    local guard = vim.inspect({ NoDefaultCurrentDirectoryInExePath = "1" })
    local outer = vim.env.NoDefaultCurrentDirectoryInExePath
    H.eq(
      start and vim.inspect(start.opts.env),
      guard,
      "the programs of the line are not looked up there either"
    )
    H.ok(start and not start.opts.clear_env, "the variable is added, nothing else is taken away")
    local text
    start = preview("cmd.exe", "terminal git log")
    H.eq(start and start.shell, quoted(cmd), ":terminal as well")
    H.eq(start and vim.inspect(start.opts.env), guard, ":terminal: its programs as well")
    H.eq(vim.env.NoDefaultCurrentDirectoryInExePath, outer, "Neovim's own environment is as before")
    install("pwsh.bat")
    install("batch-only.bat")
    start = preview("pwsh")
    H.eq(start and start.shell, quoted(pwsh), "a name without its extension")
    H.eq((preview("batch-only")), nil, "a batch file is no shell, as before")
    start = preview('pwsh -NoLogo -Command "a  b"')
    H.eq(
      start and start.shell,
      quoted(pwsh) .. ' -NoLogo -Command "a  b"',
      "the arguments of 'shell' stay"
    )
    start = preview('"pwsh.exe" -NoLogo')
    H.eq(start and start.shell, quoted(pwsh) .. " -NoLogo", "a quoted name")

    -- a path is the user's own choice
    for _, value in ipairs({
      '"C:\\\\Program Files\\\\Git\\\\bin\\\\bash.exe" --login',
      '"C:/Program Files/PowerShell/7/pwsh.exe" -NoLogo',
      "C:\\Windows\\System32\\cmd.exe",
    }) do
      start = preview(value)
      H.eq(start and start.shell, value, "a path stays as it is")
    end

    -- not on $PATH: named, and nothing is started
    start, text = preview("only-here -x")
    H.eq(start, nil, "a shell only the current folder has is not started")
    H.ok(
      text:find("only-here", 1, true) and text:find("$PATH", 1, true),
      "the preview says: " .. text
    )

    -- the user's 'shell' never changed, so nobody is told it did; also not when the start fails
    local told = 0
    local au = vim.api.nvim_create_autocmd("OptionSet", {
      pattern = "shell",
      callback = function()
        told = told + 1
      end,
    })
    vim.o.shell = "sh"
    local before = told
    fails = "no such shell"
    start, text = preview("pwsh")
    fails = nil
    vim.api.nvim_del_autocmd(au)
    H.eq(told - before, 1, "OptionSet only for the change this spec makes")
    H.ok(start, "it was tried")
    H.ok(text:find("no such shell", 1, true), "a failed start is shown: " .. text)

    -- the cursor moves on: no search of $PATH per entry
    preview("pwsh")
    local searched = 0
    uv.fs_stat = function(...)
      searched = searched + 1
      return saved.stat(...)
    end
    for _ = 1, 20 do
      preview("pwsh")
    end
    uv.fs_stat = saved.stat
    H.eq(searched, 0, "twenty previews later $PATH was not searched again")

    -- a lib.nvim from before the lookup, and a system that does not look into the current folder
    package.loaded[LIB] = setmetatable({}, {
      __index = function(_, key)
        if key ~= "program" then return lib[key] end
      end,
    })
    start = preview("pwsh -NoLogo")
    H.eq(start and start.shell, "pwsh -NoLogo", "as before with an older lib.nvim")
    H.eq(start and vim.inspect(start.opts.env), guard, "the variable needs no newer lib.nvim")
    if not real_windows then
      uv.os_uname, package.loaded[IS_WINDOWS], package.loaded[LIB] =
        saved.uname, saved.is_windows, nil
      package.loaded["cmdlog.ui.telescope-previewer"] = nil
      previewer = require("cmdlog.ui.telescope-previewer").command_previewer()
      start = preview("not-there -x")
      H.eq(start and start.shell, "not-there -x", "Linux and macOS: as before")
      H.eq(start and start.opts.env, nil, "Linux and macOS: the environment as well")
    end
  end, debug.traceback)

  uv.os_uname, uv.fs_stat, vim.fn.jobstart = saved.uname, saved.stat, saved.jobstart
  vim.api.nvim_set_current_dir(saved.cwd)
  vim.env.PATH, vim.env.PATHEXT, vim.o.shell = saved.path, saved.pathext, saved.shell
  config.options.preview_execute = saved.execute
  package.loaded["telescope.previewers"] = saved.previewers
  package.loaded["cmdlog.ui.telescope-previewer"] = saved.module
  package.loaded[LIB], package.loaded[IS_WINDOWS] = saved.lib, saved.is_windows
  vim.fn.delete(root, "rf")
  if not ran then error(problem, 0) end
end
