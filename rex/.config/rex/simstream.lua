-- A phone-shaped split that mirrors a booted simulator, picked when several are; the key closes it again.

local M = {}

local terminal = "com.superlogical.terminal"
local label = "simstream"
local phone_aspect = 0.46

local function active_window()
  local view = rex.session.view{} or {}
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then return window end
  end
end

local function open_blocks(window)
  local ids = {}
  for _, layer in ipairs(window and window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.label == label then ids[#ids + 1] = block.block_id end
    end
  end
  return ids
end

-- Share of the pane's width a phone as tall as the pane needs.
local function phone_share(block_id)
  local size = block_id and rex.block.call(terminal, "size", { target = block_id })
  if not size or not size.columns or size.columns == 0 then return 0.3 end
  local width = size.columns * size.cell_width_px
  local height = size.rows * size.cell_height_px
  return math.min(0.5, math.max(0.1, height * phone_aspect / width + 0.01))
end

local function booted()
  local r, err = rex.exec({ "/usr/bin/xcrun", "simctl", "list", "devices", "booted", "-j" }, { timeout = 20 })
  if r == nil or not r.ok then error("simstream: " .. tostring(err or r.stderr), 0) end
  local sims = {}
  for runtime, devices in pairs((rex.json.decode(r.stdout) or {}).devices or {}) do
    local os_name, version = runtime:match("([^.]+)$"):match("^(%a+)-(.+)$")
    for _, device in ipairs(devices) do
      if device.state == "Booted" then
        sims[#sims + 1] = {
          id = device.udid,
          title = device.name,
          subtitle = os_name and os_name .. " " .. version:gsub("-", ".") or runtime,
        }
      end
    end
  end
  table.sort(sims, function(a, b) return a.title .. a.id < b.title .. b.id end)
  return sims
end

function M.setup()
  rex.action{
    name = "simstream_toggle",
    title = "Simulator: Toggle Mirror",
    category = "iOS",
    keywords = "simstream iphone simulator screen",
    run = function(ctx)
      local blocks = open_blocks(active_window())
      if #blocks > 0 then
        for _, id in ipairs(blocks) do rex.block(id):close() end
        return
      end
      local sims = booted()
      local udid
      if #sims > 1 then
        udid = rex.ui.pick{ title = "Mirror a simulator", placeholder = "Filter booted simulators", items = sims }
        if type(udid) ~= "string" then return end
      end
      local command = { "/bin/sh", "-c", 'PATH=$HOME/.local/bin:/opt/homebrew/bin:$PATH exec simstream "$@"', "simstream" }
      command[#command + 1] = udid
      local _, err = rex.session.new_split{
        anchor_id = ctx.block_id,
        direction = "horizontal",
        side = "after",
        ratio = 1 - phone_share(ctx.block_id),
        focus = false,
        layout = rex.layout.block{
          flavor = terminal .. ".shell",
          label = label,
          options = { command = command },
        },
      }
      if err ~= nil then error("simstream: " .. tostring(err), 0) end
    end,
  }
  rex.bind("ctrl+cmd+i", "simstream_toggle")
end

return M
