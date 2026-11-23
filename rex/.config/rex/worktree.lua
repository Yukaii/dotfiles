-- worktree.lua — `tsm worktree` for Rex: one Rex session per git worktree.
--
-- The picker lists the repo's worktrees, then local branches, then remote
-- branches, the same rows `tsm worktree` shows. Picking a worktree switches
-- to its session (creating it on first use); picking a branch, or typing a
-- new branch name, adds a worktree first. It follows tsm's conventions, so
-- both tools agree on where worktrees live and what sessions are called:
--   path     $TSM_WORKTREE_ROOT/<repo path with / as __>/<branch with / as __>
--   session  <project> for the main worktree, <project>_<branch> otherwise
--   setup    git config --add tsm.copy .env           copied from the main worktree
--            git config tsm.postCreate "pnpm install"  typed into the new shell
--
-- Usage in init.lua:
--   require("worktree")
--   rex.bind("ctrl+alt+w", "worktree_pick")
-- or without the picker: rex do worktree_pick branch=feature/x
--
-- worktree_remove ("Worktree: Remove…") picks a linked worktree, asks before
-- removing it (and again before discarding uncommitted changes), closes its
-- session, and offers to delete the branch. Without questions:
--   rex do worktree_remove branch=feature/x yes=true [force=true] [delete_branch=yes|force|no]

local M = {}

local HOME = os.getenv("HOME") or ""
local TERMINAL = "com.superlogical.terminal"

M.root = os.getenv("TSM_WORKTREE_ROOT") or (HOME .. "/Developer/tsm_worktrees")

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function basename(p) return (p:match("([^/]+)/*$")) or p end
local function dirname(p) return (p:match("^(.*)/[^/]*$")) or "." end

local function lines(s)
  local out = {}
  for l in (s or ""):gmatch("[^\n]+") do out[#out + 1] = l end
  return out
end

local function tildify(p)
  if HOME ~= "" and p:sub(1, #HOME) == HOME then return "~" .. p:sub(#HOME + 1) end
  return p
end

local function sanitize(s) return (s:gsub("[ /]", "__")) end

-- Run argv; return the result, or raise unless it succeeded or allow_fail.
local function run(argv, cwd, allow_fail)
  local r, err = rex.exec(argv, { cwd = cwd or HOME, timeout = 20 })
  if r == nil then error(argv[1] .. ": " .. tostring(err), 0) end
  if not r.ok and not allow_fail then
    error(argv[1] .. ": " .. trim(r.stderr ~= "" and r.stderr or ("exit " .. tostring(r.code))), 0)
  end
  return r
end

local function git(cwd, ...)
  return run({ "git", "-C", cwd, ... }, cwd, true)
end

---------------------------------------------------------------------------
-- Where are we: the focused terminal's directory
---------------------------------------------------------------------------

local function url_path(u)
  local p = u:match("^file://[^/]*(/.*)$")
  return p and (p:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- The shell's reported directory (OSC 7), else its foreground process's cwd.
local function block_cwd(block_id)
  local r = rex.block.call(TERMINAL, "pwd", { block_id = block_id })
  local p = r and r.pwd and url_path(r.pwd)
  if p and p ~= "" then return p end
  r = rex.block.call(TERMINAL, "process", { block_id = block_id })
  return r and r.foreground and r.foreground.cwd
end

---------------------------------------------------------------------------
-- Repo model (mirrors tsm's worktree.sh)
---------------------------------------------------------------------------

-- The main worktree is the first entry of `git worktree list`.
local function main_root(cwd)
  local r = git(cwd, "worktree", "list", "--porcelain")
  local p = r.ok and r.stdout:match("^worktree ([^\n]+)")
  if not p then error("not a git repository: " .. tildify(cwd), 0) end
  return p
end

-- { path, branch, prunable, locked } for each non-bare worktree.
local function records(root)
  local out, cur = {}, nil
  local function flush()
    if cur and not cur.bare then
      if not cur.branch then
        local h = git(cur.path, "rev-parse", "--short", "HEAD")
        cur.branch = "detached-" .. (h.ok and trim(h.stdout) or "unknown")
      end
      out[#out + 1] = cur
    end
    cur = nil
  end
  for _, l in ipairs(lines(git(root, "worktree", "list", "--porcelain").stdout)) do
    local p = l:match("^worktree (.+)$")
    if p then
      flush(); cur = { path = p }
    elseif cur then
      local b = l:match("^branch (.+)$")
      if b then cur.branch = b:gsub("^refs/heads/", "") end
      if l:match("^prunable") then cur.prunable = true end
      if l:match("^locked") then cur.locked = true end
      if l == "bare" then cur.bare = true end
    end
  end
  flush()
  return out
end

function M.session_name(root, path, branch)
  local name = path == root and basename(root) or (basename(root) .. "_" .. branch)
  return (name:gsub("[.:]", "_"))
end

function M.path_for(root, branch)
  return M.root .. "/" .. sanitize(root:gsub("^/", "")) .. "/" .. sanitize(branch)
end

-- "✚2 ↑1 ↓3", or "✓" when clean.
local function status_text(path)
  local r = git(path, "status", "--porcelain=v2", "--branch")
  if not r.ok then return nil end
  local dirty, ahead, behind = 0, 0, 0
  for _, l in ipairs(lines(r.stdout)) do
    local a, b = l:match("^# branch%.ab %+(%d+) %-(%d+)")
    if a then ahead, behind = tonumber(a), tonumber(b)
    elseif not l:match("^#") then dirty = dirty + 1 end
  end
  local parts = {}
  if dirty > 0 then parts[#parts + 1] = "✚" .. dirty end
  if ahead > 0 then parts[#parts + 1] = "↑" .. ahead end
  if behind > 0 then parts[#parts + 1] = "↓" .. behind end
  return #parts > 0 and table.concat(parts, " ") or "✓"
end

-- refname -> relative commit date, most recent first.
local function refs(root, pattern)
  local out = {}
  local r = git(root, "for-each-ref", "--sort=-committerdate",
    "--format=%(refname:short)%09%(committerdate:relative)", pattern)
  for _, l in ipairs(lines(r.stdout)) do
    local ref, when = l:match("^([^\t]+)\t(.*)$")
    if ref then out[#out + 1] = { ref = ref, when = when } end
  end
  return out
end

---------------------------------------------------------------------------
-- Rex sessions
---------------------------------------------------------------------------

local function sessions_by_label()
  local out = {}
  local r = rex.call("session.list", {})
  for _, s in ipairs(r and r.sessions or {}) do
    if out[s.label] == nil then out[s.label] = s.session_id end
  end
  return out
end

-- Ask the app that ran the action to show the session. Outside the app
-- (rex do with Remote Control off) this fails; the session still exists.
local function show(session_id)
  local ok, err = pcall(rex.client.queue, "session.select", { session_id = session_id })
  if not ok then rex.log("info", "worktree: session is ready, but can't switch to it: " .. tostring(err)) end
  return session_id
end

-- Call a method on a session other than the action's own; the server only
-- accepts those once this connection is attached to the session.
local function call_in(session_id, method, params)
  rex.call("session.attach", { session_id = session_id })
  local r, err = rex.call(method, params)
  pcall(rex.call, "session.detach", { session_id = session_id })
  return r, err
end

-- Type text into a session's first terminal, the way tsm send-keys its hook.
local function type_into(session_id, block_id, text)
  local _, err = call_in(session_id, "block.method", {
    session_id = session_id, block_id = block_id, method = "write", args = { data = text .. "\r" },
  })
  if err then rex.log("warn", "worktree: postCreate hook not sent: " .. tostring(err)) end
end

-- Close a session, like tsm killing the worktree's tmux session.
local function destroy(session_id)
  local _, err = call_in(session_id, "session.destroy", { session_id = session_id })
  if err then rex.log("warn", "worktree: session not closed: " .. tostring(err)) end
end

-- Switch to the worktree's session, creating it in the worktree directory.
-- Returns the session id and, when it was just created, its first block.
local function ensure_session(root, path, branch)
  local name = M.session_name(root, path, branch)
  local existing = sessions_by_label()[name]
  if existing then return existing end
  local r, err = rex.call("session.create", {
    label = name,
    initial_windows = { {
      window_label = branch,
      layout = rex.layout.block{ flavor = TERMINAL .. ".shell", options = { cwd = path } },
    } },
  })
  if r == nil then error("session.create: " .. tostring(err), 0) end
  return r.session_id, r.initial_windows[1].block_ids[1]
end

function M.open(root, path, branch)
  return show((ensure_session(root, path, branch)))
end

---------------------------------------------------------------------------
-- Creating worktrees
---------------------------------------------------------------------------

local function has_local_branch(root, branch)
  return git(root, "show-ref", "--verify", "--quiet", "refs/heads/" .. branch).ok
end

local function post_create(root, target, session_id, block_id)
  for _, f in ipairs(lines(git(root, "config", "--get-all", "tsm.copy").stdout)) do
    local src, dst = root .. "/" .. f, target .. "/" .. f
    if run({ "test", "-e", src }, root, true).ok and not run({ "test", "-e", dst }, root, true).ok then
      run({ "mkdir", "-p", dirname(dst) }, root, true)
      run({ "cp", "-R", src, dst }, root, true)
    end
  end
  local hook = trim(git(root, "config", "--get", "tsm.postCreate").stdout)
  if hook ~= "" and block_id then type_into(session_id, block_id, hook) end
end

-- create(root, branch[, remote_ref]): add the worktree (or reuse the one the
-- branch already has) and switch to its session.
function M.create(root, branch, remote_ref)
  branch = trim(branch or "")
  if branch == "" then error("no branch name given", 0) end
  if not git(root, "check-ref-format", "--branch", branch).ok then
    error("invalid branch name: " .. branch, 0)
  end
  for _, w in ipairs(records(root)) do
    if w.branch == branch then return M.open(root, w.path, branch) end
  end

  local target = M.path_for(root, branch)
  if run({ "test", "-e", target }, root, true).ok then
    error("path already exists: " .. tildify(target), 0)
  end
  run({ "mkdir", "-p", dirname(target) }, root)

  -- No local branch: track the remote branch of that name when exactly one exists.
  local is_local = has_local_branch(root, branch)
  if not is_local and not remote_ref then
    local matches = lines(git(root, "for-each-ref", "--format=%(refname:short)", "refs/remotes/*/" .. branch).stdout)
    if #matches == 1 then remote_ref = matches[1] end
  end

  local add
  if is_local then
    add = { "worktree", "add", target, branch }
  elseif remote_ref then
    add = { "worktree", "add", "--track", "-b", branch, target, remote_ref }
  else
    add = { "worktree", "add", "-b", branch, target }
  end
  local r = git(root, (table.unpack or unpack)(add))
  if not r.ok then
    local msg = lines(r.stderr ~= "" and r.stderr or r.stdout)
    error("worktree add failed: " .. (msg[#msg] or ("exit " .. tostring(r.code))), 0)
  end

  local session_id, block_id = ensure_session(root, target, branch)
  post_create(root, target, session_id, block_id)
  return show(session_id)
end

---------------------------------------------------------------------------
-- Picker
---------------------------------------------------------------------------

-- Item ids encode what to do: "wt\t<path>\t<branch>", "br\t<branch>",
-- "rb\t<branch>\t<remote ref>".
local function items(root, here_session)
  local open = sessions_by_label()
  local out, taken = {}, {}

  for _, w in ipairs(records(root)) do
    taken[w.branch] = true
    local name = M.session_name(root, w.path, w.branch)
    local missing = w.prunable or not run({ "test", "-d", w.path }, root, true).ok
    local tags = {}
    if w.path == root then tags[#tags + 1] = "main" end
    if w.locked then tags[#tags + 1] = "locked" end
    tags[#tags + 1] = missing and "✗ missing" or status_text(w.path)
    -- Worktrees in the standard place are known by branch; show other paths.
    if w.path:sub(1, #M.root + 1) ~= M.root .. "/" then tags[#tags + 1] = tildify(w.path) end
    local detail
    if open[name] and open[name] == here_session then detail = "here"
    elseif open[name] then detail = "open" end
    out[#out + 1] = {
      id = "wt\t" .. w.path .. "\t" .. w.branch,
      title = w.branch,
      subtitle = table.concat(tags, " · "),
      detail = detail,
      icon = "folder",
    }
  end

  for _, b in ipairs(refs(root, "refs/heads")) do
    if not taken[b.ref] then
      taken[b.ref] = true
      out[#out + 1] = { id = "br\t" .. b.ref, title = b.ref, subtitle = "branch · " .. b.when,
                        detail = "new worktree", icon = "arrow.triangle.branch" }
    end
  end

  -- Remote branches with no local counterpart (e.g. PR branches).
  for _, b in ipairs(refs(root, "refs/remotes")) do
    local name = b.ref:match("^[^/]+/(.+)$")
    if name and name ~= "HEAD" and not taken[name] then
      taken[name] = true
      out[#out + 1] = { id = "rb\t" .. name .. "\t" .. b.ref, title = name, subtitle = b.ref .. " · " .. b.when,
                        detail = "new worktree", icon = "icloud.and.arrow.down" }
    end
  end
  return out
end

M.items = items

local function accept(root, res)
  if type(res) == "table" and res.text then return M.create(root, res.text) end
  local kind, a, b = res:match("^(%a+)\t([^\t]*)\t?(.*)$")
  if kind == "wt" then
    if not run({ "test", "-d", a }, root, true).ok then
      error("worktree for '" .. b .. "' is missing; run `git worktree prune`", 0)
    end
    return M.open(root, a, b)
  elseif kind == "br" then
    return M.create(root, a)
  elseif kind == "rb" then
    return M.create(root, a, b)
  end
end

-- The main worktree for the action: from cwd=, else the focused terminal.
local function action_root(ctx, args)
  local cwd = args.cwd or (ctx.block_id and block_cwd(ctx.block_id))
  if not cwd or cwd == "" then error("no directory: focus a terminal in a git repo, or pass cwd=", 0) end
  return main_root(cwd)
end

rex.action{
  name = "worktree_pick",
  title = "Worktree: Open in Session…",
  category = "Worktree",
  description = "Switch to a git worktree's session, or create a worktree from a branch (tsm worktree).",
  keywords = "git worktree branch session workspace tsm switch",
  args = { cwd = "string?", branch = "string?" },
  run = function(ctx, args)
    local root = action_root(ctx, args)
    if args.branch and args.branch ~= "" then return M.create(root, args.branch) end

    local res, why, detail = rex.ui.pick{
      title = basename(root) .. " worktrees",
      placeholder = "Filter, or type a new branch name",
      confirm = "Create worktree",
      items = items(root, ctx.session_id),
      allow_other = true,
    }
    if res == nil then
      if why ~= "cancelled" then rex.log("warn", "worktree picker: " .. tostring(why) .. " " .. (detail or "")) end
      return
    end
    return accept(root, res)
  end,
}

---------------------------------------------------------------------------
-- Removing worktrees (tsm's ctrl-x)
---------------------------------------------------------------------------

-- A yes/no question in the palette. `yes` is the confirming row's title.
local function ask(title, yes, subtitle, no)
  local res, why = rex.ui.pick{
    title = title,
    items = {
      { id = "yes", title = yes, subtitle = subtitle, icon = "trash" },
      { id = "no", title = no or "Cancel", icon = "xmark" },
    },
  }
  if res == nil and why ~= "cancelled" then rex.log("warn", "worktree: " .. tostring(why)) end
  return res == "yes"
end

-- Remove the worktree at `path`. opts: yes (skip the questions), force
-- (discard uncommitted changes), delete_branch ("yes", "force", or "no";
-- left out, ask). `here` is the session the action ran from: if that's the
-- one going away, the app moves to the main worktree's session first.
function M.remove(root, path, branch, opts, here)
  opts = opts or {}
  if path == root then error("refusing to remove the main worktree", 0) end
  local name = M.session_name(root, path, branch)
  local session_id = sessions_by_label()[name]
  -- Leave the session before it goes away: the app moves to the main worktree.
  local function close_session()
    if not session_id then return end
    if session_id == here then M.open(root, root, "") end
    destroy(session_id)
  end

  if not run({ "test", "-d", path }, root, true).ok then
    git(root, "worktree", "prune")
    close_session()
    return "pruned stale worktree metadata for " .. branch
  end

  local changes = lines(git(path, "status", "--short").stdout)
  local force = false
  if #changes > 0 then
    if not opts.force then
      if opts.yes then error(branch .. " has " .. #changes .. " uncommitted changes; pass force=true", 0) end
      local shown = {}
      for i = 1, math.min(#changes, 4) do shown[i] = trim(changes[i]) end
      if #changes > 4 then shown[#shown + 1] = "…" end
      if not ask("Remove " .. branch .. "?", "Discard " .. #changes .. " changes and remove",
                 table.concat(shown, "  ")) then return end
    end
    force = true
  elseif not opts.yes and not ask("Remove " .. branch .. "?", "Remove worktree", tildify(path)) then
    return
  end

  local rm = { "worktree", "remove" }
  if force then rm[#rm + 1] = "--force" end
  rm[#rm + 1] = path
  local r = git(root, (table.unpack or unpack)(rm))
  if not r.ok then error("worktree remove failed: " .. trim(r.stderr), 0) end
  close_session()

  local result = "removed worktree " .. branch
  if branch:match("^detached%-") then return result end
  local del = opts.delete_branch
  if del == nil then
    if opts.yes then return result end
    del = ask("Delete branch " .. branch .. "?", "Delete branch", nil, "Keep branch") and "yes" or "no"
  end
  if del == "no" or del == false then return result end
  if del ~= "force" and not git(root, "branch", "-d", branch).ok then
    if opts.yes or opts.delete_branch == "yes" then return result .. "; kept " .. branch .. " (not fully merged)" end
    if not ask(branch .. " is not fully merged", "Force delete branch", "Its unmerged commits are lost", "Keep branch") then
      return result
    end
    del = "force"
  end
  if del == "force" then
    local d = git(root, "branch", "-D", branch)
    if not d.ok then return result .. "; branch delete failed: " .. trim(d.stderr) end
  end
  return result .. " and branch " .. branch
end

rex.action{
  name = "worktree_remove",
  title = "Worktree: Remove…",
  category = "Worktree",
  description = "Remove a git worktree, close its session, and optionally delete its branch (tsm worktree remove).",
  keywords = "git worktree branch session delete remove prune tsm",
  args = { cwd = "string?", branch = "string?", yes = "boolean?", force = "boolean?", delete_branch = "string?" },
  run = function(ctx, args)
    local root = action_root(ctx, args)
    local candidates = {}
    for _, w in ipairs(records(root)) do
      if w.path ~= root then candidates[#candidates + 1] = w end
    end

    local target
    if args.branch and args.branch ~= "" then
      for _, w in ipairs(candidates) do if w.branch == args.branch then target = w end end
      if not target then error("no linked worktree for branch '" .. args.branch .. "'", 0) end
    else
      if #candidates == 0 then error("no worktrees to remove in " .. basename(root), 0) end
      local open, rows = sessions_by_label(), {}
      for i, w in ipairs(candidates) do
        local missing = w.prunable or not run({ "test", "-d", w.path }, root, true).ok
        local tags = { missing and "✗ missing (prune)" or status_text(w.path) }
        if w.locked then tags[#tags + 1] = "locked" end
        if open[M.session_name(root, w.path, w.branch)] then tags[#tags + 1] = "session open" end
        rows[i] = { id = tostring(i), title = w.branch, subtitle = table.concat(tags, " · "),
                    detail = tildify(w.path), icon = "folder" }
      end
      local res = rex.ui.pick{
        title = "Remove " .. basename(root) .. " worktree",
        placeholder = "Filter worktrees", confirm = "Remove…", items = rows,
      }
      if res == nil then return end
      target = candidates[tonumber(res)]
    end

    local result = M.remove(root, target.path, target.branch, {
      yes = args.yes, force = args.force,
      delete_branch = args.delete_branch ~= "" and args.delete_branch or nil,
    }, ctx.session_id)
    if result then rex.log("info", "worktree: " .. result) end
    return result
  end,
}

return M
