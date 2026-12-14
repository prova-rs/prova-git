---@meta git
--- prova-git: the local git state of the commit under test. Editor-only type stub for
--- `require("git")`; keep it in sync with init.lua's public API.

---@class git.Change
---@field path string                the path, exact (spaces, tabs, non-ASCII unquoted)
---@field kind "modified"|"added"|"deleted"|"typechanged"|"renamed"|"copied"|"untracked"|"unmerged"
---@field staged? boolean            the index differs (not set for untracked or unmerged)
---@field unstaged? boolean          the work tree differs (not set for untracked or unmerged)
---@field from? string               a rename's or copy's old path
---@field conflict? string           an unmerged path's two-letter code, like "UU"

---@class git.Status
---@field oid? string        HEAD's full SHA, nil before the first commit
---@field head? string       the branch, nil when detached
---@field upstream? string   the upstream, like "origin/main", when there is one
---@field ahead? integer     commits ahead of the upstream, as of the last fetch
---@field behind? integer    commits behind the upstream, as of the last fetch
---@field pushed boolean     an upstream exists and the branch is 0 ahead of it
---@field clean boolean      no changes: nothing modified, staged, untracked or unmerged (ignored files don't count)
---@field changes git.Change[]

local git = {}

--- How long one git call may take.
---@type { git: string }
git.timeouts = {}

--- The git state of the work tree at dir (default prova.root), from one
--- `git status --porcelain=v2 --branch -z`. Raises when dir isn't in a git work tree.
---@param dir? string
---@return git.Status
function git.status(dir) end

return git
