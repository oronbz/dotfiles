-- A file browser split in the focused pane's folder; the key closes it again.

local M = {}

local panes = require("panes")
local label = "files"

function M.setup()
  rex.action{
    name = "files_toggle",
    title = "Files: Toggle Browser",
    category = "Files",
    keywords = "file browser folder finder explorer",
    run = function(ctx)
      if panes.close_labelled(label) then return end
      local split, err = rex.session.new_split{
        anchor_id = ctx.block_id,
        direction = "horizontal",
        side = "before",
        ratio = 0.3,
        focus = true,
        layout = rex.layout.block{
          flavor = "com.superlogical.fs.browser",
          label = label,
          options = { working_dir = panes.focused_dir(ctx) },
        },
      }
      if err ~= nil then error("files: " .. tostring(err), 0) end
      -- The browser has no option for hidden files, only this key.
      rex.block(split.block_ids[1]):input{ parts = { { key = "." } } }
    end,
  }
  rex.bind("shift+cmd+e", "files_toggle")
end

return M
