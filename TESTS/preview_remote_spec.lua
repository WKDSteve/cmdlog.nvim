-- TESTS/preview_remote_spec.lua — the file preview runs by itself on every cursor move, so it does not look at a
-- file of another computer (on Windows that connects there and signs the account in).

return function(H)
  local policy = require("cmdlog.ui.preview_policy")
  for _, cmd in ipairs({
    [[e \\otherpc\share\x]],
    "split //otherpc/share/x",
    [[vs \\?\UNC\otherpc\share\x]],
  }) do
    local plan = policy.plan(cmd)
    H.eq(plan.allowed, false, cmd)
    H.eq(plan.reason, "remote", cmd)
    H.eq(
      table.concat(policy.explain(cmd, plan), "\n"):find("another computer", 1, true) ~= nil,
      true,
      cmd
    )
  end
  H.eq(policy.plan("e init.lua").allowed, true, "a file of this computer")
  H.eq(policy.plan([[e C:\\Users\\x.txt]]).allowed, true, "a path with a drive")
end
