-- TESTS/health_optional_spec.lua: `:checkhealth cmdlog` names every optional plugin it can use,
-- whether that plugin is installed or not.

return function(H)
  local ok = H.ok

  local stubs = {
    ["lib.nvim.bindings.usercmd.composer"] = { checkhealth = function() end },
    ["lib.nvim.deps.health"] = { report_for = function() end, pointer_for = function() end },
  }

  ---Run the health check with `mod` faked as installed or missing and return the report as one text.
  ---@param mod string
  ---@param installed boolean
  ---@return string
  local function report(mod, installed)
    local lines = {}
    local recorder = setmetatable({}, {
      __index = function()
        return function(msg)
          lines[#lines + 1] = tostring(msg)
        end
      end,
    })

    local saved_health = vim.health
    local saved_loaded, saved_preload = {}, package.preload[mod]
    local names = vim.tbl_keys(stubs)
    names[#names + 1] = mod
    for _, name in ipairs(names) do
      saved_loaded[name] = package.loaded[name]
      package.loaded[name] = stubs[name]
    end
    if installed then
      package.loaded[mod] = {}
    else
      package.preload[mod] = function()
        error("module '" .. mod .. "' not found (simulated)")
      end
    end
    vim.health = recorder

    local done, err = pcall(require("cmdlog.health").check)

    vim.health = saved_health
    package.preload[mod] = saved_preload
    for _, name in ipairs(names) do
      package.loaded[name] = saved_loaded[name]
    end
    ok(done, "check() runs to completion: " .. tostring(err))
    return table.concat(lines, "\n")
  end

  for _, case in ipairs({
    { "which-key", "which-key found", "which-key not installed" },
  }) do
    local mod, found, missing = case[1], case[2], case[3]
    ok(report(mod, true):find(found, 1, true) ~= nil, "installed: " .. found)
    ok(report(mod, false):find(missing, 1, true) ~= nil, "missing: " .. missing)
  end
end
