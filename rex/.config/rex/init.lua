-- Rex configuration. Reload with `rex config reload`, check with `rex config check`.

rex.bind("cmd+v", "pane.paste")
rex.bind("shift+cmd+k", "com.superlogical.terminal.clear")

-- Kakoune pickers from the rex.kak plugin (lua/kak.lua, installed by
-- kak-bundle). Each picker is an action named kak_<picker>:
-- kak_files, kak_git_files, kak_git_changed, kak_pr_diff_files, kak_buffers,
-- kak_buffers_delete, kak_mru, kak_grep, kak_grep_buffer, kak_lines,
-- kak_md_heading, kak_diff_files, kak_symbols, kak_workspace_symbols,
-- kak_filetypes, kak_files_nav, kak_clients.
-- They are also reachable from Kakoune with `:pick <picker>` and from the
-- command palette under "Kakoune:".
package.path = os.getenv("HOME") .. "/.config/kak/bundle/rex-kak/lua/?.lua;" .. package.path
local ok, kak = pcall(require, "kak")
if ok then
  kak.ui = "auto" -- "auto" (palette when available), "palette", or "fzf"
else
  print("rex.kak is not installed (run :bundle-install in Kakoune): " .. tostring(kak))
end

-- Git worktrees as Rex sessions, like `tsm worktree` (worktree.lua): pick a
-- worktree to switch to its session, or a branch / typed name to create one.
require("worktree")
rex.bind("ctrl+alt+w", "worktree_pick")

-- Bind them from Rex. A key-bound picker acts on the Kakoune client in the
-- focused pane. Examples:
-- rex.bind("cmd+p", "kak_git_files")
-- rex.bind("shift+cmd+f", "kak_grep")
-- rex.bind("shift+cmd+f", "kak_grep", { all = true })
-- rex.bind("ctrl+k>b", "kak_buffers")
-- rex.bind("ctrl+k>s", "kak_symbols")
