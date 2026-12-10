-- Floating popups for terminal tools, opened in the focused pane's folder.

local M = {}

local terminal = "com.superlogical.terminal"
local popup_size = 0.96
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

local function floating_layers()
  local ids = {}
  local view = rex.session.view{}
  for _, window in ipairs(view and view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      if layer.kind == "floating" then ids[layer.layer_id] = true end
    end
  end
  return ids
end

-- Floating layer each action last opened, by action name.
local opened = {}

local function toggling(name, run)
  return function(ctx, args)
    local layer = opened[name]
    opened[name] = nil
    if layer and floating_layers()[layer] then
      rex.session.close_layer{ layer_id = layer }
      return
    end
    local before = floating_layers()
    local result = run(ctx, args)
    for id in pairs(floating_layers()) do
      if not before[id] then opened[name] = id end
    end
    return result
  end
end

local function open(label, command, ctx, size)
  local margin = (1 - size) / 2
  local layer, err = rex.session.new_layer{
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
  return layer
end

-- A small unfocused pane with a spinner; close it with rex.session.close_layer.
local function loading(text)
  local layer = rex.session.new_layer{
    bounds = { 0.351, 0.45, 0.3, 0.06 },
    focus = false,
    layout = rex.layout.block{
      flavor = terminal .. ".shell",
      label = "loading",
      options = { command = { "/bin/sh", "-c", [[
printf '\033[?25l'
while :; do
  for f in ⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏; do printf '\r %s %s' "$f" "$0"; sleep 0.08; done
done]], text } },
    },
  }
  return layer and layer.layer_id
end

-- Every action registered inside `register` toggles the popup it opens.
function M.toggling(register)
  local action = rex.action
  rex.action = function(spec)
    spec.run = toggling(spec.name, spec.run)
    return action(spec)
  end
  local ok, err = pcall(register)
  rex.action = action
  if not ok then error(err, 0) end
end

function M.setup()
  M.toggling(function()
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
exec tuicr]] }, ctx, popup_size)
      end,
    }

    rex.action{
      name = "review_requests_pick",
      title = "tuicr: Review Requests…",
      category = "Review",
      keywords = "pull request pr reviewer requested github gh",
      run = function(ctx)
        local spinner = loading("Loading review requests…")
        local r, err = rex.exec({ "/bin/sh", "-c", path .. [[
exec gh search prs --review-requested=@me --state=open --sort=updated --limit=100 \
  --json repository,number,title,author,updatedAt,url,isDraft]] }, { timeout = 30 })
        if spinner then rex.session.close_layer{ layer_id = spinner } end
        if r == nil then error("review requests: " .. tostring(err), 0) end
        if not r.ok then error("review requests: " .. ((r.stderr ~= "" and r.stderr) or r.stdout):gsub("%s+$", ""), 0) end
        local prs = rex.json.decode(r.stdout) or {}
        if #prs == 0 then error("review requests: no open pull requests are waiting for your review", 0) end
        local items = {}
        for _, pr in ipairs(prs) do
          items[#items + 1] = {
            id = pr.url,
            title = (pr.isDraft and "[draft] " or "") .. pr.title,
            subtitle = pr.repository.name .. " #" .. pr.number .. " · " .. pr.author.login,
            detail = pr.updatedAt:sub(1, 10),
            icon = "branch",
          }
        end
        local url = rex.ui.pick{ title = "Review requests · " .. #prs, placeholder = "Filter pull requests", items = items }
        if type(url) ~= "string" then return end
        -- Closing the picker hands focus back to the pane it opened from, after this popup took it.
        -- Config actions have no timers, so the popup takes focus back itself once that has happened.
        open("tuicr", { "/bin/sh", "-c", path .. [[
(sleep 0.15; rex focus "$REX_BLOCK" >/dev/null 2>&1) &
exec tuicr pr "$0"]], url }, ctx, popup_size)
      end,
    }

    rex.action{
      name = "visor_toggle",
      title = "Visor: Toggle",
      category = "Visor",
      run = function(ctx)
        open("visor", { "/bin/sh", "-c", path .. "exec visor" }, ctx, popup_size)
      end,
    }
  end)

  rex.bind("ctrl+cmd+r", "tuicr_popup")
  rex.bind("ctrl+shift+cmd+r", "review_requests_pick")
  rex.bind("shift+cmd+g", "visor_toggle")
end

return M
