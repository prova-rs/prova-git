-- prova-git: the local git state of the commit under test, read with one
-- `git status --porcelain=v2 --branch -z`. docs/design/contract.md is the spec; each claim is proven
-- in proofs/.
--
--   local git = require("git")
--   local s = git.status()            -- prova.root
--   s.oid, s.head, s.clean, s.pushed  -- the commit, the branch, nothing uncommitted, upstream has it

local M = {}

--- How long one git call may take; a consumer may change it.
M.timeouts = { git = "30s" }

-- Settings that would change what status reports are fixed on the command line, which outranks
-- every config file: paths verbatim, renames detected, every untracked file listed.
local CONFIG = { "core.quotepath=false", "status.renames=true", "status.showUntrackedFiles=all" }

local function fail(msg)
	error("git: " .. msg, 0)
end

local function argv(dir)
	local a = { "git" }
	for _, c in ipairs(CONFIG) do a[#a + 1] = "-c"; a[#a + 1] = c end
	for _, x in ipairs({ "-C", dir, "status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all" }) do
		a[#a + 1] = x
	end
	return a
end

local function split_nul(s)
	local out, i = {}, 1
	while i <= #s do
		local j = s:find("\0", i, true)
		if not j then out[#out + 1] = s:sub(i); break end
		out[#out + 1] = s:sub(i, j - 1)
		i = j + 1
	end
	return out
end

-- The kind of a changed entry from its XY codes: X the index (staged), Y the work tree (unstaged).
local function kind_of(xy)
	local x, y = xy:sub(1, 1), xy:sub(2, 2)
	if x == "A" then return "added" end
	if x == "D" or y == "D" then return "deleted" end
	if x == "T" or y == "T" then return "typechanged" end
	return "modified"
end

local function change(path, kind, xy)
	local c = { path = path, kind = kind }
	if xy then
		c.staged = xy:sub(1, 1) ~= "."
		c.unstaged = xy:sub(2, 2) ~= "."
	end
	return c
end

local function fields(n)
	return "^(%S%S) " .. ("%S+ "):rep(n) .. "(.+)$"
end
local ORDINARY, RENAMED, UNMERGED = fields(6), fields(7), fields(8)

--- The git state of the work tree at dir (default prova.root).
---@param dir? string
function M.status(dir)
	dir = dir or prova.root
	if type(dir) ~= "string" or dir == "" then fail("status takes a directory path") end
	local res = shell.run(argv(dir), { timeout = M.timeouts.git, env = { GIT_OPTIONAL_LOCKS = "0" } })
	if not res:ok() then
		local why = (res.stderr or ""):gsub("%s+$", "")
		if why:find("not a git repository", 1, true) or why:find("must be run in a work tree", 1, true)
			or why:find("cannot change to", 1, true) then
			fail(dir .. " is not a git work tree")
		end
		fail("git status in " .. dir .. " failed: " .. why)
	end

	local s = { changes = {} }
	local records = split_nul(res.stdout or "")
	local i = 1
	while i <= #records do
		local r = records[i]
		local key, value = r:match("^# branch%.(%S+) (.*)$")
		if key == "oid" then
			if value ~= "(initial)" then s.oid = value end
		elseif key == "head" then
			if value ~= "(detached)" then s.head = value end
		elseif key == "upstream" then
			s.upstream = value
		elseif key == "ab" then
			local a, b = value:match("^%+(%d+) %-(%d+)$")
			s.ahead, s.behind = tonumber(a), tonumber(b)
		elseif r:sub(1, 2) == "1 " then
			local xy, path = r:sub(3):match(ORDINARY)
			s.changes[#s.changes + 1] = change(path, kind_of(xy), xy)
		elseif r:sub(1, 2) == "2 " then
			local xy, rest = r:sub(3):match(RENAMED)
			local c = change(rest, xy:find("C", 1, true) and "copied" or "renamed", xy)
			c.from = records[i + 1]
			s.changes[#s.changes + 1] = c
			i = i + 1
		elseif r:sub(1, 2) == "u " then
			local xy, path = r:sub(3):match(UNMERGED)
			local c = change(path, "unmerged", nil)
			c.conflict = xy
			s.changes[#s.changes + 1] = c
		elseif r:sub(1, 2) == "? " then
			s.changes[#s.changes + 1] = change(r:sub(3), "untracked", nil)
		end
		i = i + 1
	end
	s.clean = #s.changes == 0
	-- A branch whose upstream has every commit, as of the last fetch: what this run can know offline.
	s.pushed = s.upstream ~= nil and s.ahead == 0
	return s
end

return M
