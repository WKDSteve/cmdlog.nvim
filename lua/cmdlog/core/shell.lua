---@module 'cmdlog.core.shell'
--- Utilities to detect the user's interactive shell and read its history.
--- Supports POSIX shells (bash, zsh, fish, ksh, csh), nushell (nu) and PowerShell
--- (Windows PowerShell and PowerShell Core / pwsh) on Windows and Unix-like systems.
--- Detection strategy:
---  - Prefer vim.env.SHELL if set (POSIX style path like /bin/zsh).
---  - If SHELL is unset (common on Windows), probe known history-file locations and
---    pick the first that exists.
---  - For PowerShell, respect platform differences:
---      * Windows: use $env:APPDATA\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt
---      * Unix-like: use XDG path ~/.local/share/powershell/PSReadLine/ConsoleHost_history.txt
--- Notes:
---  - This module only *reads* history files; it does not interact with running shells.
---  - The PSReadLine history file format is plain text (one command per line).
---  - The module expands ~ and environment variables before checking existence.
---  - Detection/lookup failures are reported via return values only (empty
---    string / false), never via notify() -- this is low-level, reusable by
---    both pickers and :checkhealth, and each caller decides whether and how
---    to surface a failure to the user (see cmdlog.health, which already has
---    its own vim.health.warn() for exactly this case).
local write_atomic = require("lib.nvim.fs.write.atomic")

local M = {}

--- Map of supported shells to a canonical ID. Values are not final paths but keys
--- that are later expanded depending on platform and config.
---@type table<string,string>
local supported_shells = {
  zsh = "zsh",
  bash = "bash",
  fish = "fish",
  nu = "nu",
  ksh = "ksh",
  csh = "csh",
  powershell = "powershell", -- covers both Windows PowerShell and pwsh when detected
  pwsh = "powershell",
}

--- Default history locations (template strings). These may contain ~ or require
--- combining environment variables (APPDATA) on Windows.
---@type table<string,string>
local default_history_templates = {
  zsh = "~/.zsh_history",
  bash = "~/.bash_history",
  fish = "~/.local/share/fish/fish_history",
  nu = "~/.config/nushell/history.txt",
  ksh = "~/.ksh_history",
  csh = "~/.history",
  -- PowerShell: Windows uses %APPDATA%/... ; Unix-like uses XDG location
  powershell_windows = "%APPDATA%\\Microsoft\\Windows\\PowerShell\\PSReadLine\\ConsoleHost_history.txt",
  powershell_unix = "~/.local/share/powershell/PSReadLine/ConsoleHost_history.txt",
}

--- Utility: expand a path template into an absolute path, handling:
---  - leading ~ -> HOME
---  - %VARNAME% -> environment variable (Windows style)
---  - $VARNAME -> env var (POSIX style)
---  - returns expanded string
--- Delegates the ~/%VAR%/$VAR expansion to lib.nvim.cross.fs.expand_path
--- (this module's own version re-implemented the same thing by hand).
---@internal
---@param tpl string
---@return string
local function expand_path_template(tpl)
  if not tpl or tpl == "" then return "" end

  local expanded = require("lib.nvim.cross.fs.expand_path")(tpl)

  -- normalize forward slashes (vim.readfile and fs checks accept / on Windows)
  expanded = expanded:gsub("\\", "/")

  return expanded
end

--- Utility: check whether a file exists (string path). Uses fs_stat for a
--- robust cross-platform check.
---
--- `vim.uv` only exists from Neovim 0.10; `vim.loop` is its name before that.
---@internal
---@param path string
---@return boolean
local function file_exists(path)
  if not path or path == "" then return false end
  local uv = vim.uv or vim.loop
  local stat = uv.fs_stat(path)
  return stat ~= nil and stat.type == "file"
end

--- The supported shell `SHELL` names (its basename, e.g. /bin/zsh -> zsh, on Windows without the `.exe`), or nil
--- when it is unset or unknown.
---@internal
---@return string|nil
local function shell_from_env()
  local shell_env = vim.env.SHELL or ""
  if shell_env == "" then return nil end
  local basename = (shell_env:match("([^/\\]+)$") or shell_env):lower():gsub("%.exe$", "")
  return supported_shells[basename]
end

--- The history format a file name stands for, by the default names of the shells; nil for any other name.
---@type table<string, string>
local format_by_file_name = {
  [".zsh_history"] = "zsh",
  [".bash_history"] = "bash",
  ["fish_history"] = "fish",
  ["ConsoleHost_history.txt"] = "powershell",
}

--- Returns the detected shell name (one of supported_shells keys) or empty string if none.
--- Detection order:
---  1. If vim.env.SHELL present -> use its basename if supported.
---  2. If SHELL absent (Windows), probe likely history files (PowerShell, cmd alternatives).
---  3. If still unknown, return "" and the caller will handle the warning.
---@return string
function M.get_shell_name()
  -- 1) Prefer SHELL environment variable (POSIX)
  local from_env = shell_from_env()
  if from_env then return from_env end

  -- 2) If SHELL missing or not supported, try to detect by probing history file locations.
  --    This helps on Windows where SHELL is commonly unset.
  -- Build candidate list in preferred order (PowerShell first on Windows).
  local is_windows = require("lib.nvim.cross.platform.is_windows")()

  local candidates = {}
  if is_windows then
    -- Prefer PowerShell on Windows
    table.insert(candidates, "powershell")
    table.insert(candidates, "pwsh")
    -- also consider bash/zsh via WSL or Git Bash if their history exists under HOME
    table.insert(candidates, "bash")
    table.insert(candidates, "zsh")
    table.insert(candidates, "fish")
    table.insert(candidates, "nu")
    table.insert(candidates, "ksh")
    table.insert(candidates, "csh")
  else
    -- Unix-like: probe common shells
    table.insert(candidates, "zsh")
    table.insert(candidates, "bash")
    table.insert(candidates, "fish")
    table.insert(candidates, "nu")
    table.insert(candidates, "ksh")
    table.insert(candidates, "csh")
    -- also check PowerShell Core location on Unix-like systems
    table.insert(candidates, "pwsh")
  end

  for _, cand in ipairs(candidates) do
    local path_tpl
    if cand == "powershell" or cand == "pwsh" then
      if is_windows then
        path_tpl = default_history_templates.powershell_windows
      else
        path_tpl = default_history_templates.powershell_unix
      end
    else
      path_tpl = default_history_templates[cand]
    end
    local expanded = expand_path_template(path_tpl)
    if file_exists(expanded) then
      -- normalized key
      if cand == "pwsh" then return "powershell" end
      return cand
    end
  end

  -- 3) Nothing found
  return ""
end

--- The configured `shell_history_path`, expanded, when it is set and the file exists; nil otherwise.
---@internal
---@return string|nil
local function configured_history_path()
  local cfg = require("cmdlog.config")
  local override = cfg and cfg.options and cfg.options.shell_history_path or "default"
  if type(override) == "string" and override ~= "default" and override ~= "" then
    local expanded = expand_path_template(override)
    if file_exists(expanded) then return expanded end
  end
  return nil
end

--- Returns the full path to the detected shell's history file, or "" on failure.
--- If config.options.shell_history_path is set and not "default", that value is respected
--- (expanded). Otherwise the default templates are used and expanded.
---@return string
function M.get_shell_history_path()
  -- Allow override from plugin config (if present). A configured path that is
  -- missing falls through to detection below; the caller decides whether/how
  -- to report this (see cmdlog.health).
  local configured = configured_history_path()
  if configured then return configured end

  local shell = M.get_shell_name()
  if shell == "" then return "" end

  local is_windows = require("lib.nvim.cross.platform.is_windows")()
  local tpl
  if shell == "powershell" then
    if is_windows then
      tpl = default_history_templates.powershell_windows
    else
      tpl = default_history_templates.powershell_unix
    end
  else
    tpl = default_history_templates[shell]
  end

  if not tpl then return "" end

  local expanded = expand_path_template(tpl)
  if not file_exists(expanded) then return "" end

  return expanded
end

--- The shell whose format `path` (from `get_shell_history_path()`) is read and
--- rewritten in; `""` means one command per line (PLAIN).
---
--- A supported `SHELL` decides. Without one, a configured `shell_history_path`
--- goes by its file name (`.zsh_history`, `.bash_history`, `fish_history`,
--- `ConsoleHost_history.txt`) and
--- is otherwise PLAIN: probing the default histories would pick the format of
--- whichever shell happens to have one in the home (zsh before bash), not that
--- of the file the user pointed at. Only a detected default path takes the
--- format of the shell it was detected for.
---@internal
---@param path string
---@return string
local function format_shell(path)
  local from_env = shell_from_env()
  if from_env then return from_env end
  if path ~= "" and path == configured_history_path() then
    return format_by_file_name[vim.fs.basename(path)] or ""
  end
  return M.get_shell_name()
end

--- The user's `shell_history.parse` override: the escape hatch for a history
--- format the built-in parsers don't know (a custom `HISTTIMEFORMAT`, a
--- wrapper that rewrites the file, a shell not listed here at all). See
--- `M.custom_matcher` for the other half deletion needs.
---
--- The whole function type is given a name because `(fun(...): T)|nil` is read
--- as `fun(...): T|nil` -- the parentheses do not help, and the union then
--- applies to the *return value* instead of to the function.
---
--- `shell` is the detected shell's canonical name, or `""` when detection found
--- none -- the parser still runs, since being handed a file whose shell this
--- module cannot name is precisely the case the escape hatch is for.
---@alias Cmdlog.ShellHistoryParser fun(lines: string[], shell: string): string[]

---@internal
---@return Cmdlog.ShellHistoryParser|nil
local function custom_parser()
  local cfg = require("cmdlog.config").options.shell_history
  if type(cfg) == "table" and type(cfg.parse) == "function" then return cfg.parse end
  return nil
end

--- The user's `shell_history.matches`, if any.
---
--- Named the same way as `Cmdlog.ShellHistoryParser` above, for the same
--- reason (LLS-13): `(fun(...): T)|nil` is read as `fun(...): T|nil`, the
--- union landing on the return value instead of the function itself.
---@alias Cmdlog.ShellHistoryMatcher fun(line: string, cmd: string): boolean
---
--- Parsing and deleting are two halves of one format: `delete_entry` has to
--- find the *raw line* a parsed command came from in order to remove it. A
--- custom parser without a matching `matches` is therefore incomplete, and
--- `delete_entry` refuses rather than falling back to the built-in matcher --
--- guessing here rewrites a history file, and the wrong guess deletes the
--- wrong lines.
---@internal
---@return Cmdlog.ShellHistoryMatcher|nil
function M.custom_matcher()
  local cfg = require("cmdlog.config").options.shell_history
  if type(cfg) == "table" and type(cfg.matches) == "function" then return cfg.matches end
  return nil
end

--- True when a parser was configured, whether or not a matcher was.
---@internal
---@return boolean
function M.has_custom_parser()
  return custom_parser() ~= nil
end

---@class Cmdlog.ShellFormat
---@field parse_line fun(line: string): string|nil  The command a raw history line holds, if any
---@field matches fun(line: string, cmd: string): boolean  Whether a raw line parses to `cmd`
---@field continues? fun(line: string, prev: string): boolean  Whether `line` is more of the entry `prev` belongs to
---@field joins? boolean  Whether those lines are part of the command, not data about it
---@field stamp? string  Pattern of a line that dates the entry below it
---@field detect? fun(lines: string[]): Cmdlog.ShellFormat  The format of this file, for a shell that writes several

---@internal
---fish escapes a backslash as `\\` and a line break as `\n` and nothing else; a
---quote stands as it is (`\"` is read as a quote too, fish never writes it).
---@param raw string
---@return string
local function fish_decode(raw)
  local escapes = { ["\\"] = "\\", n = "\n", ['"'] = '"' }
  return (raw:gsub("\\(.)", escapes))
end

--- One command per line with no extra syntax: what every plain-text history
--- format degrades to. Better a picker with slightly noisy entries than an
--- empty one, so this is also the fallback for an unknown or undetected shell
--- (nushell is exactly this).
---@type Cmdlog.ShellFormat
local PLAIN = {
  parse_line = function(line)
    if line ~= "" then return line end
  end,
  matches = function(line, cmd)
    return line == cmd
  end,
}

--- zsh writes the bytes 0x83-0xA2 (and NUL) to its history as the byte 0x83 followed by the byte xor 32; most
--- characters outside ASCII have such a byte. Only a string which is wholly in that form is decoded: a file that
--- something else wrote holds these bytes as they are.
---@param cmd string
---@return string
local function zsh_unmetafy(cmd)
  local out, i = {}, 1
  while i <= #cmd do
    local byte = cmd:byte(i)
    if byte == 0x83 then
      local follow = cmd:byte(i + 1)
      local plain = follow and bit.bxor(follow, 32)
      if not plain or plain < 0x83 or plain > 0xA2 then return cmd end
      out[#out + 1] = string.char(plain)
      i = i + 2
    elseif byte > 0x83 and byte <= 0xA2 then
      return cmd
    else
      out[#out + 1] = string.char(byte)
      i = i + 1
    end
  end
  return table.concat(out)
end

--- zsh with EXTENDED_HISTORY: `: 1609459200:0;command`
local ZSH_EXTENDED = "^: *%d+:%d+;%s*(.*)$"

--- A line break inside a zsh command is written as backslash, newline.
---@param prev string
---@return boolean
local function zsh_continues(_, prev)
  return prev:sub(-1) == "\\"
end

---@type Cmdlog.ShellFormat
local ZSH_WITH_STAMPS = {
  parse_line = function(line)
    return line:match(ZSH_EXTENDED)
  end,
  matches = function(line, cmd)
    return line:match(ZSH_EXTENDED) == cmd
  end,
  continues = zsh_continues,
  joins = true,
  decode = zsh_unmetafy,
}

--- zsh's default: the command alone, a `;` in it included.
---@type Cmdlog.ShellFormat
local ZSH_PLAIN = {
  parse_line = PLAIN.parse_line,
  matches = PLAIN.matches,
  continues = zsh_continues,
  joins = true,
  decode = zsh_unmetafy,
}

--- Parsing a history file and finding the raw line of a parsed command are two
--- halves of one format, so they sit side by side here: `delete_entry` must
--- mirror `get_shell_history` exactly, and one table keeps them in step.
---@type table<string, Cmdlog.ShellFormat>
local SHELLS = {
  -- which of the two forms a file is in shows in its lines
  zsh = {
    parse_line = ZSH_PLAIN.parse_line,
    matches = ZSH_PLAIN.matches,
    detect = function(lines)
      for _, line in ipairs(lines) do
        if line:match(ZSH_EXTENDED) then return ZSH_WITH_STAMPS end
      end
      return ZSH_PLAIN
    end,
  },
  -- plain lines, or with timestamps commented (#1609459200)
  bash = {
    parse_line = function(line)
      if line ~= "" and not line:match("^#%d+") then return line end
    end,
    matches = PLAIN.matches,
    stamp = "^#%d+$",
  },
  -- fish YAML-ish entries: - cmd: '...'
  fish = {
    parse_line = function(line)
      local raw = line:match("^%s*%- cmd:%s*(.*)")
      if raw and raw ~= "" then return fish_decode(raw) end
    end,
    matches = function(line, cmd)
      local raw = line:match("^%s*%- cmd:%s*(.*)")
      if not raw then return false end
      return fish_decode(raw) == cmd
    end,
    -- `  when: …` and `  paths:` belong to the `- cmd:` above them
    continues = function(line)
      return line:match("^%s") ~= nil and not line:match("^%s*%- cmd:")
    end,
  },
  nu = PLAIN,
  -- PSReadLine ends every line of a multi-line command but the last in a backtick
  powershell = {
    parse_line = PLAIN.parse_line,
    matches = PLAIN.matches,
    continues = function(_, prev)
      return prev:sub(-1) == "`"
    end,
    joins = true,
  },
}
SHELLS.ksh = SHELLS.bash
SHELLS.csh = SHELLS.bash

--- The format `lines` of a `shell` history file are in.
---@param shell string
---@param lines string[]
---@return Cmdlog.ShellFormat
local function format_of(shell, lines)
  local fmt = SHELLS[shell] or PLAIN
  return fmt.detect and fmt.detect(lines) or fmt
end

--- Whether line `i` is more of the entry above it rather than one of its own.
---@param fmt Cmdlog.ShellFormat
---@param lines string[]
---@param i integer
---@return boolean
local function is_continuation(fmt, lines, i)
  return i > 1 and fmt.continues ~= nil and fmt.continues(lines[i], lines[i - 1])
end

--- The command of the entry that starts at line `i`, whole: a multi-line one with its line breaks, so
--- that commands which share their first line stay apart. The lines stand as the file holds them.
---@param fmt Cmdlog.ShellFormat
---@param lines string[]
---@param i integer
---@return string|nil
local function entry_command(fmt, lines, i)
  local cmd = fmt.parse_line(lines[i])
  if not cmd or not fmt.joins then return cmd end
  local last = i
  while last < #lines and is_continuation(fmt, lines, last + 1) do
    last = last + 1
  end
  if last > i then cmd = cmd .. "\n" .. table.concat(lines, "\n", i + 1, last) end
  return fmt.decode and fmt.decode(cmd) or cmd
end

--- Every command read from the detected shell's history file, parsed per that
--- shell's format (or via `shell_history.parse`, if configured).
---@return string[] history lines (commands)
function M.get_shell_history()
  ---@type string[]
  local history = {}

  local path = M.get_shell_history_path()
  if path == "" then return history end

  -- readfile returns a table of lines
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok or not lines or vim.tbl_isempty(lines) then return history end

  -- An unknown shell is not a reason to throw the file away. Reaching this
  -- point means a path was resolved and read, and past the override branch of
  -- `get_shell_history_path()` that only happens for an explicitly configured
  -- `shell_history_path` -- the user pointed at this file by hand. Bailing
  -- here discarded it and left `:Cmdlog shell` silently empty, which is the
  -- normal case on Windows: SHELL is unset there, so detection falls back to
  -- probing, and a machine whose PSReadLine history is not at the APPDATA
  -- default (and which has no ~/.bash_history) matches no candidate at all.
  -- Both the `shell_history.parse` escape hatch -- documented as covering "a
  -- shell not listed here at all" -- and the generic one-command-per-line
  -- fallback below handle "" fine; this guard was what kept that fallback
  -- from ever being reachable.
  local shell = format_shell(path)

  local parse = custom_parser()
  if parse then
    -- A user parser runs over data read off disk; a fault in it should leave
    -- the picker empty, not break `:Cmdlog shell` with a stack trace.
    local ok_parse, parsed = pcall(parse, lines, shell)
    if not ok_parse then
      require("lib.nvim.notify")
        .create("[cmdlog]")
        .warn("shell_history.parse failed: " .. tostring(parsed))
      return history
    end
    if type(parsed) ~= "table" then
      require("lib.nvim.notify")
        .create("[cmdlog]")
        .warn("shell_history.parse must return a list of strings")
      return history
    end
    for _, cmd in ipairs(parsed) do
      if type(cmd) == "string" and cmd ~= "" then table.insert(history, cmd) end
    end
    return history
  end

  local fmt = format_of(shell, lines)
  for i = 1, #lines do
    local cmd = not is_continuation(fmt, lines, i) and entry_command(fmt, lines, i)
    if cmd and cmd ~= "" then table.insert(history, cmd) end
  end

  return history
end

--- Returns true if the raw history-file `line` parses to `cmd` for the given shell.
--- Mirrors the per-shell parsing in `M.get_shell_history()`.
---@internal
---@param fmt Cmdlog.ShellFormat
---@param line string
---@param cmd string
---@return boolean
local function line_matches_command(fmt, line, cmd)
  local custom = M.custom_matcher()
  if custom then
    local ok, matched = pcall(custom, line, cmd)
    -- A matcher that errors must not be read as "yes, delete this line".
    return ok and matched == true
  end

  return fmt.matches(line, cmd)
end

--- The lines which stand with others below one date line, by index. bash keeps a command of several
--- lines that way, but so are commands saved under one date: which of the two it is cannot be told,
--- so no line of such a block is deleted on its own. Lines above the first date line (all of them in
--- a file without dates) are entries of their own, as bash reads them.
---@internal
---@param lines string[]
---@param stamp string
---@return table<integer, boolean>
local function lines_sharing_a_stamp(lines, stamp)
  local shared = {}
  local first -- the first line below the latest date line
  local function close(last)
    if first and last > first then
      for i = first, last do
        shared[i] = true
      end
    end
  end
  for i, line in ipairs(lines) do
    if line:match(stamp) then
      close(i - 1)
      first = i + 1
    end
  end
  close(#lines)
  return shared
end

--- Deletes every occurrence of `cmd` from the detected shell's history file.
--- This rewrites the file on disk, so a confirmation prompt is shown unless
--- `opts.skip_confirm` is set. Async: `on_done(ok, err)` fires once the
--- (possible) confirmation dialog resolves, since cmdlog.ui.confirm.ask is
--- callback-based.
---
--- In a file with date lines (bash, ksh, csh), a matching line which shares its
--- date with other lines stays. When every match is such a line, nothing is
--- written and `ok` is false; when only some are, the others are deleted, `ok`
--- is true and `err` says how many lines were left.
---@param cmd string
---@param opts? { skip_confirm?: boolean }
---@param on_done fun(ok: boolean, err: string|nil)
function M.delete_entry(cmd, opts, on_done)
  opts = opts or {}

  if M.has_custom_parser() and not M.custom_matcher() then
    on_done(
      false,
      "shell_history.parse is set without shell_history.matches -- refusing to "
        .. "rewrite the history file, since the built-in matcher does not know "
        .. "your format and would delete the wrong lines"
    )
    return
  end

  local path = M.get_shell_history_path()
  if path == "" then
    on_done(false, "no shell history file detected")
    return
  end

  -- the same format `get_shell_history` parsed the file in
  local shell = format_shell(path)

  --- Reads the file's CURRENT content and splits it into what would be kept
  --- vs. removed for `cmd`. Called once up front (for the confirmation
  --- prompt's count) and again immediately before writing (see `do_write`
  --- below) -- an unbounded amount of wall-clock time can pass between the
  --- two while an async confirmation dialog is open, and a live shell may
  --- append to this file continuously in that window (ERR-30: re-verify
  --- against the current text right before overwriting, don't write a
  --- stale scan).
  ---@internal
  ---@return { kept: string[], removed: integer, left: integer }|nil scan
  ---@return string|nil err
  local function scan()
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or not lines then return nil, "could not read " .. path end

    -- An entry can be more than the line its command is on. Whatever belongs
    -- to a removed line goes with it: left behind, a fish `when:` would date
    -- the entry above, and the rest of a multi-line zsh command would become
    -- a command of its own. Not for a user format, which only `matches` knows.
    local fmt = M.custom_matcher() and PLAIN or format_of(shell, lines)
    local shared = fmt.stamp and lines_sharing_a_stamp(lines, fmt.stamp) or {}
    local kept = {}
    local removed, left = 0, 0
    local dropping = false
    for i, line in ipairs(lines) do
      local continuation = is_continuation(fmt, lines, i)
      local matched = false
      if not continuation then
        -- a user format matches line by line: it is PLAIN here, which joins nothing
        if fmt.joins then
          matched = entry_command(fmt, lines, i) == cmd
        else
          matched = line_matches_command(fmt, line, cmd)
        end
      end
      if matched and shared[i] then
        left = left + 1
        matched = false
      end
      if matched then
        removed = removed + 1
        dropping = true
        -- its date line goes with it: a line that is removed has one to itself
        if fmt.stamp and kept[#kept] and kept[#kept]:match(fmt.stamp) then kept[#kept] = nil end
      elseif not (dropping and continuation) then
        dropping = false
        table.insert(kept, line)
      end
    end
    return { kept = kept, removed = removed, left = left }, nil
  end

  ---@internal
  --- Why a scan that removes nothing does so.
  ---@param result { left: integer }
  ---@return string
  local function nothing_removed(result)
    if result.left == 0 then return "not found in " .. path end
    return ("not deleted from %s: %d matching line(s) share a timestamp with other lines and may be part of a longer command"):format(
      path,
      result.left
    )
  end

  local first, scan_err = scan()
  if not first then
    on_done(false, scan_err)
    return
  end
  if first.removed == 0 then
    on_done(false, nothing_removed(first))
    return
  end

  local function do_write()
    local fresh, err = scan()
    if not fresh then
      on_done(false, err)
      return
    end
    if fresh.removed == 0 then
      on_done(false, nothing_removed(fresh))
      return
    end

    -- Byte for byte what `writefile` would put there (`readfile` hands a NUL over as a line break), but the
    -- history is replaced in one step: a write that breaks off leaves the old file, not a short one.
    local out = {}
    for i, line in ipairs(fresh.kept) do
      out[i] = line:gsub("\n", "\0") .. "\n"
    end
    local ok_write, err_write = write_atomic(path, table.concat(out))
    if not ok_write then
      on_done(false, tostring(err_write))
      return
    end
    if fresh.left == 0 then
      on_done(true)
      return
    end
    on_done(
      true,
      ("%d matching line(s) left in %s: they share a timestamp with other lines and may be part of a longer command"):format(
        fresh.left,
        path
      )
    )
  end

  if opts.skip_confirm then
    do_write()
    return
  end

  -- cmdlog.ui.confirm answers through lib.nvim's shared dialog (a "no" unless the
  -- user said yes; vim.ui.select when the dialog cannot open) -- every other
  -- function in this module reads shell history without it.
  local question = ("Delete %d occurrence(s) of '%s' from shell history file?\n%s"):format(
    first.removed,
    cmd,
    path
  )
  if first.left > 0 then
    question = question
      .. ("\n%d more stay: they share a timestamp with other lines."):format(first.left)
  end
  require("cmdlog.ui.confirm").ask({
    question = question,
    on_answer = function(yes)
      if not yes then
        on_done(false, "cancelled")
        return
      end
      do_write()
    end,
  })
end

return M
