-- Helpers shared by the actions that open panes.

local M = {}

local terminal = "com.superlogical.terminal"

local function decode(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function M.focused_dir(ctx)
  local r = ctx.block_id and rex.block.call(terminal, "pwd", { target = ctx.block_id })
  local url = r and r.pwd
  if url == nil then return os.getenv("HOME") end
  return decode(url:gsub("^file://[^/]*", ""))
end

local function active_window()
  local view = rex.session.view{} or {}
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then return window end
  end
end

function M.focused_block()
  local window = active_window()
  return window and window.focused_block_id
end

-- Closes the active window's panes with this label; false when there are none.
function M.close_labelled(label)
  local window = active_window()
  local ids = {}
  for _, layer in ipairs(window and window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.label == label then ids[#ids + 1] = block.block_id end
    end
  end
  for _, id in ipairs(ids) do rex.block(id):close() end
  return #ids > 0
end

return M
