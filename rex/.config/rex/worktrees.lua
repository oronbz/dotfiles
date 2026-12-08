-- Git worktrees as tabs: a picker to open or create one, removal that closes its panes.
-- Creating and removing run the zsh functions gwa and gwr. From a shell they call back into
-- worktree_tab and worktree_close; from the palette the tabs are handled here, because
-- commands an action starts don't have `rex` on their PATH.

local M = {}

local terminal = "com.superlogical.terminal"

local function decode(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function block_dir(block_id)
  local b = rex.block(block_id)
  if b == nil then return nil end
  local p = b:process{}
  if p and p.foreground and p.foreground.cwd then return p.foreground.cwd end
  local r = b:pwd{}
  return r and r.pwd and decode(r.pwd:gsub("^file://[^/]*", ""))
end

local function inside(dir, root)
  return dir ~= nil and (dir == root or dir:sub(1, #root + 1) == root .. "/")
end

local function git(dir, args)
  local argv = { "git", "-C", dir }
  for _, a in ipairs(args) do argv[#argv + 1] = a end
  local r = rex.exec(argv, { timeout = 20 })
  if r == nil or not r.ok then return nil end
  return (r.stdout:gsub("%s+$", ""))
end

local function repo_root(dir)
  local common = git(dir, { "rev-parse", "--path-format=absolute", "--git-common-dir" })
  return common and (common:gsub("/%.git$", ""))
end

local function worktrees(root)
  local out = git(root, { "worktree", "list", "--porcelain" }) or ""
  local list, current = {}, nil
  for line in (out .. "\n"):gmatch("([^\n]*)\n") do
    local path = line:match("^worktree (.+)")
    if path then
      current = { path = path, name = path:match("([^/]+)$") }
      list[#list + 1] = current
    elseif current then
      current.branch = line:match("^branch refs/heads/(.+)") or current.branch
      if line == "detached" then current.branch = "detached" end
    end
  end
  return list
end

local function terminal_blocks()
  local view = rex.session.view{} or {}
  local found = {}
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.creator_name == terminal then
          found[#found + 1] = { id = block.block_id, window_id = window.window_id, window_label = window.label }
        end
      end
    end
  end
  return found
end

local function open_tab(path, label)
  for _, block in ipairs(terminal_blocks()) do
    if block.window_label == label or block_dir(block.id) == path then
      rex.session.focus_window{ window_id = block.window_id }
      return
    end
  end
  local w, err = rex.session.new_window{
    focus = true,
    layout = rex.layout.block{ flavor = terminal .. ".shell", options = { cwd = path } },
  }
  if w == nil then error("worktree: " .. tostring(err), 0) end
  rex.session.set_window_label{ window_id = w.window_id, label = label }
end

local function close_panes(path, keep)
  local closed = 0
  for _, block in ipairs(terminal_blocks()) do
    if block.id ~= keep and inside(block_dir(block.id), path) then
      rex.block(block.id):close()
      closed = closed + 1
    end
  end
  return closed
end

local function run_zsh(fn, args, dir)
  local argv = { "/bin/zsh", "-lic", fn .. ' "$@"', fn }
  for _, a in ipairs(args) do argv[#argv + 1] = a end
  local r, err = rex.exec(argv, { cwd = dir, timeout = 180, env = { REX_SESSION = false, REX_BLOCK = false, HERDR_ENV = false } })
  if r == nil then error(fn .. ": " .. tostring(err), 0) end
  return r
end

local function fail(fn, r)
  local msg = ((r.stderr ~= "" and r.stderr) or r.stdout):gsub("%s+$", "")
  error(fn .. ": " .. msg, 0)
end

local function focused_root(ctx)
  local dir = ctx.block_id and block_dir(ctx.block_id)
  local root = dir and repo_root(dir)
  if root == nil then error("worktree: the focused pane isn't in a git repository", 0) end
  return root
end

function M.setup()
  rex.action{
    name = "worktree_pick",
    title = "Worktree: Open or New…",
    category = "Worktree",
    keywords = "git worktree gwa branch",
    run = function(ctx)
      local root = focused_root(ctx)
      local items = { { id = "+new", title = "New worktree…", icon = "plus" } }
      for _, wt in ipairs(worktrees(root)) do
        items[#items + 1] = { id = wt.path, title = wt.name, subtitle = wt.path, detail = wt.branch, icon = "branch" }
      end
      local choice = rex.ui.pick{ title = "Worktrees · " .. root:match("([^/]+)$"), placeholder = "Filter worktrees", items = items }
      if type(choice) ~= "string" then return end
      if choice ~= "+new" then
        open_tab(choice, choice:match("([^/]+)$"))
        return
      end
      local branch = rex.ui.input{ title = "New worktree", placeholder = "branch or slug, e.g. infra/GETT-123-thing", confirm = "Create worktree" }
      if branch == nil or branch:match("^%s*$") then return end
      local r = run_zsh("gwa", { (branch:gsub("^%s+", ""):gsub("%s+$", "")) }, root)
      if not r.ok then fail("gwa", r) end
      local path
      for line in r.stdout:gmatch("[^\n]+") do
        if line:match("^/") then path = line end
      end
      if path == nil then error("gwa: created, but printed no worktree path", 0) end
      open_tab(path, path:match("([^/]+)$"))
    end,
  }

  rex.action{
    name = "worktree_remove",
    title = "Worktree: Remove…",
    category = "Worktree",
    keywords = "git worktree gwr delete",
    run = function(ctx)
      local root = focused_root(ctx)
      local items = {}
      for _, wt in ipairs(worktrees(root)) do
        if wt.path ~= root then
          items[#items + 1] = { id = wt.path, title = wt.name, subtitle = wt.path, detail = wt.branch, icon = "branch" }
        end
      end
      if #items == 0 then error("worktree: " .. root .. " has no other worktrees", 0) end
      local path = rex.ui.pick{ title = "Remove worktree", placeholder = "Filter worktrees", confirm = "Remove", items = items }
      if type(path) ~= "string" then return end
      local r = run_zsh("gwr", { path }, root)
      if r.ok then close_panes(path) return end
      local force = rex.ui.pick{
        title = "Not removed: " .. ((r.stderr ~= "" and r.stderr) or r.stdout):gsub("%s+$", ""):sub(1, 120),
        items = { { id = "force", title = "Remove anyway (--force), discarding changes" }, { id = "keep", title = "Keep it" } },
      }
      if force ~= "force" then return end
      r = run_zsh("gwr", { path, "--force" }, root)
      if not r.ok then fail("gwr", r) end
      close_panes(path)
    end,
  }

  rex.action{
    name = "worktree_tab",
    title = "Worktree: Open Tab",
    category = "Worktree",
    args = { path = "string", label = "string?" },
    run = function(_, args)
      open_tab(args.path, args.label or args.path:match("([^/]+)$"))
    end,
  }

  rex.action{
    name = "worktree_close",
    title = "Worktree: Close Its Panes",
    category = "Worktree",
    args = { path = "string", keep = "string?" },
    run = function(_, args)
      return { closed = close_panes(args.path, args.keep) }
    end,
  }

  rex.bind("shift+cmd+o", "worktree_pick")
end

return M
