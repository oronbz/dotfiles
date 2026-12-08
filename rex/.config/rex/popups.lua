-- Floating popups for terminal tools, opened in the focused pane's folder.

local M = {}

local terminal = "com.superlogical.terminal"
local path = "PATH=$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH; "

local function decode(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function focused_dir(ctx)
  local r = ctx.block_id and rex.block.call(terminal, "pwd", { target = ctx.block_id })
  local url = r and r.pwd
  if url == nil then return os.getenv("HOME") end
  return decode(url:gsub("^file://[^/]*", ""))
end

local function find_layer(label)
  local view = rex.session.view{}
  for _, window in ipairs(view and view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if layer.kind == "floating" and block.label == label then return layer.layer_id end
      end
    end
  end
end

local function open(label, command, ctx, size)
  local margin = (1 - size) / 2
  local _, err = rex.session.new_layer{
    -- Rex docks a floating pane on the side its centre leans to; a centred one docks left.
    bounds = { margin + 0.001, margin, size, size },
    focus = true,
    layout = rex.layout.block{
      flavor = terminal .. ".shell",
      label = label,
      options = { command = command, cwd = focused_dir(ctx) },
    },
  }
  if err ~= nil then error(label .. ": " .. tostring(err), 0) end
end

function M.setup()
  rex.action{
    name = "tuicr_popup",
    title = "tuicr: Review Changes",
    category = "Review",
    run = function(ctx)
      open("tuicr", { "/bin/sh", "-c", path .. [[
if ! git rev-parse --git-dir >/dev/null 2>&1; then
  printf 'tuicr: %s is not a git repository. Press Enter to close.' "$PWD"
  read -r _
  exit 1
fi
exec tuicr]] }, ctx, 0.9)
    end,
  }

  rex.action{
    name = "visor_toggle",
    title = "Visor: Toggle",
    category = "Visor",
    run = function(ctx)
      local layer = find_layer("visor")
      if layer then
        rex.session.close_layer{ layer_id = layer }
      else
        open("visor", { "/bin/sh", "-c", path .. "exec visor" }, ctx, 0.9)
      end
    end,
  }

  rex.bind("ctrl+cmd+r", "tuicr_popup")
  rex.bind("shift+cmd+g", "visor_toggle")
end

return M
