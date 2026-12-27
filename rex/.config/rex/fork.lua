-- Opens the focused pane's repository in the Fork app.

local M = {}

local panes = require("panes")

function M.setup()
  rex.action{
    name = "fork_open",
    title = "Fork: Open Repository",
    category = "Git",
    keywords = "fork git client repository",
    run = function(ctx)
      local dir = panes.focused_dir(ctx)
      -- The fork CLI exits 0 without opening anything outside a repository.
      local repo = rex.exec({ "/usr/bin/git", "-C", dir, "rev-parse", "--git-dir" }, { timeout = 10 })
      if repo == nil or not repo.ok then error("fork: " .. dir .. " is not a git repository", 0) end
      local r, err = rex.exec({ "/usr/local/bin/fork", "open" }, { cwd = dir, timeout = 10 })
      if r == nil then error("fork: " .. tostring(err), 0) end
      if not r.ok then error("fork: " .. r.stderr:gsub("%s+$", ""), 0) end
    end,
  }
  rex.bind("shift+cmd+f", "fork_open")
end

return M
