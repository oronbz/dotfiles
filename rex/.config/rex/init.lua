rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("cmd+o", "session.switch")
rex.bind("cmd+shift+r", "session.rename")
rex.bind("ctrl+cmd+t", "client.tab.rename")

-- Written by `plannotator-tui rex install`, absent until that runs.
local has_annotate, annotate = pcall(require, "plannotator.annotate")
if has_annotate then annotate.setup{ placement = "popup", keys = { annotate_newest = "shift+cmd+a", annotate_last = "ctrl+shift+cmd+a" } } end

require("popups").setup()
require("worktrees").setup()
