-- TESTS/preview_job_lifetime_spec.lua — a `:!` preview (preview_execute) must not leave commands
-- behind: no open stdin to wait on, and the job ends with the preview buffer or after a time limit.
-- No process is started: jobstart and jobstop are stand-ins.

return function(H)
  local config = require("cmdlog.config")
  local saved = {
    execute = config.options.preview_execute,
    previewers = package.loaded["telescope.previewers"],
    module = package.loaded["cmdlog.ui.telescope-previewer"],
    jobstart = vim.fn.jobstart,
    jobstop = vim.fn.jobstop,
  }
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(spec)
      return spec
    end,
  }
  package.loaded["cmdlog.ui.telescope-previewer"] = nil

  local started, stopped, job_opts = 0, {}, nil
  vim.fn.jobstart = function(_, opts)
    started = started + 1
    job_opts = opts
    return started
  end
  vim.fn.jobstop = function(id)
    stopped[#stopped + 1] = id
    return 1
  end
  config.options.preview_execute = true

  local module = require("cmdlog.ui.telescope-previewer")
  module.timeout_ms = 50
  local previewer = module.command_previewer()
  local function preview()
    local bufnr = vim.api.nvim_create_buf(false, true)
    previewer.define_preview({ state = { bufnr = bufnr } }, { value = "!sort" }, nil)
    return bufnr
  end

  local bufnr = preview()
  H.eq(job_opts and job_opts.stdin, "null", "the command gets no stdin to wait on")
  vim.api.nvim_buf_delete(bufnr, { force = true })
  H.eq(table.concat(stopped, ","), "1", "the job ends with its preview buffer")

  bufnr = preview()
  vim.wait(1000, function()
    return #stopped > 1
  end)
  H.eq(table.concat(stopped, ","), "1,2", "a command that does not end is stopped")
  H.ok(
    table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n"):find("stopped", 1, true),
    "and the preview says so"
  )
  vim.api.nvim_buf_delete(bufnr, { force = true })

  stopped = {}
  bufnr = preview()
  job_opts.on_exit(3, 0)
  vim.wait(200)
  H.eq(table.concat(stopped, ","), "", "a command that ended by itself is left alone")
  vim.api.nvim_buf_delete(bufnr, { force = true })

  config.options.preview_execute = saved.execute
  package.loaded["telescope.previewers"] = saved.previewers
  package.loaded["cmdlog.ui.telescope-previewer"] = saved.module
  vim.fn.jobstart = saved.jobstart
  vim.fn.jobstop = saved.jobstop
end
