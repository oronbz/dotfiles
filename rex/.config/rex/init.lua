rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("cmd+shift+r", "session.rename")
rex.bind("ctrl+cmd+t", "client.tab.rename")

local popups = require("popups")

-- Written by `plannotator-tui rex install`, absent until that runs.
local has_annotate, annotate = pcall(require, "plannotator.annotate")
if has_annotate then
  popups.toggling(function()
    annotate.setup{ placement = "popup", keys = { annotate_newest = "shift+cmd+a", annotate_last = "ctrl+shift+cmd+a" } }
  end)
end

popups.setup()
require("worktrees").setup()
require("simstream").setup()
require("files").setup()
require("fork").setup()
