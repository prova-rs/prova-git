-- Self-test for prova-git: real repositories built in temporary directories, read with git.status.
-- The proofs' own git commands ignore the user's configuration; git.status runs as a consumer's
-- would. docs/design/contract.md, "What is proven where".

local git = require("git")
local C = "docs/design/contract.md#"
local NEEDS = { "git" }
local ENV = { GIT_CONFIG_GLOBAL = "/dev/null", GIT_CONFIG_NOSYSTEM = "1" }

-- git with a fixed identity, unsigned commits, and no user or system configuration.
local function g(dir, args, opts)
	local argv = { "git", "-c", "user.name=prova", "-c", "user.email=prova@example.invalid",
		"-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", "-C", dir }
	for _, a in ipairs(args) do argv[#argv + 1] = a end
	local res = shell.run(argv, { env = ENV, timeout = "60s" })
	if not (opts and opts.may_fail) and not res:ok() then
		error("git " .. table.concat(args, " ") .. " failed: " .. res.stdout .. res.stderr, 0)
	end
	return (res.stdout:gsub("%s+$", ""))
end

local function repo(t, name)
	local dir = t:tempdir(name)
	g(dir, { "init", "-q", "-b", "main" })
	return dir
end

local function write(dir, path, text)
	fs.write(dir .. "/" .. path, text)
end

local function commit_all(dir, message)
	g(dir, { "add", "-A" })
	g(dir, { "commit", "-q", "-m", message })
end

local function by_path(s)
	local out = {}
	for _, c in ipairs(s.changes) do out[c.path] = c end
	return out
end

prova.test("the namespace carries status and timeouts, and status reads prova.root by default", { requires = NEEDS, covers = C .. "namespace" }, function(t)
	t:expect(type(git.status)):equals("function")
	t:expect(type(git.timeouts)):equals("table")
	local here = git.status()
	t:expect(here.oid):equals(git.status(prova.root).oid)
	local head = shell.run({ "git", "-C", prova.root, "rev-parse", "HEAD" }, { timeout = "30s", check = true })
	t:expect(here.oid):equals((head.stdout:gsub("%s+$", "")))
end)

prova.test("status runs one git status as an argv, bounded, lock-free, with its settings fixed", { covers = C .. "invocation" }, function(t)
	local real, calls = shell.run, {}
	shell.run = function(argv, opts)
		calls[#calls + 1] = { argv = argv, opts = opts or {} }
		return { code = 0, stdout = "# branch.oid (initial)\0# branch.head main\0", stderr = "", ok = function() return true end }
	end
	t:defer(function() shell.run = real end)
	local saved = git.timeouts.git
	t:defer(function() git.timeouts.git = saved end)

	git.status("/some/repo")
	t:expect(#calls, "git calls"):equals(1)
	t:expect(type(calls[1].argv), "an argv, not a shell string"):equals("table")
	t:expect(table.concat(calls[1].argv, " ")):equals("git -c core.quotepath=false -c status.renames=true "
		.. "-c status.showUntrackedFiles=all -C /some/repo status --porcelain=v2 --branch -z --untracked-files=all")
	t:expect(calls[1].opts.timeout):equals("30s")
	t:expect(calls[1].opts.env.GIT_OPTIONAL_LOCKS):equals("0")
	git.timeouts.git = "5s"
	git.status("/some/repo")
	t:expect(calls[2].opts.timeout, "a consumer's timeout"):equals("5s")
end)

prova.test("a directory outside any work tree, or none at all, is refused by name", { requires = NEEDS, covers = C .. "not-a-repo" }, function(t)
	local plain = t:tempdir("plain")
	for _, dir in ipairs({ plain, plain .. "/does-not-exist" }) do
		local ok, err = pcall(git.status, dir)
		t:expect(ok, dir):is_false()
		t:expect(tostring(err), dir):contains(dir .. " is not a git work tree")
	end
	local bare = t:tempdir("bare")
	g(bare, { "init", "-q", "--bare" })
	local ok, err = pcall(git.status, bare)
	t:expect(ok, "a bare repository"):is_false()
	t:expect(tostring(err)):contains("not a git work tree")
end)

prova.test("oid and head: none before the first commit, the full SHA after, no branch when detached", { requires = NEEDS, covers = C .. "commit-and-branch" }, function(t)
	local dir = repo(t, "commits")
	local empty = git.status(dir)
	t:expect(empty.oid, "before the first commit"):is_nil()
	t:expect(empty.head):equals("main")
	t:expect(empty.clean):is_true()

	write(dir, "a.txt", "a\n")
	commit_all(dir, "one")
	local s = git.status(dir)
	t:expect(s.oid):equals(g(dir, { "rev-parse", "HEAD" }))
	t:expect(s.oid):matches("^%x+$")
	t:expect(#s.oid):equals(40)
	t:expect(s.head):equals("main")

	g(dir, { "checkout", "-q", "--detach" })
	local detached = git.status(dir)
	t:expect(detached.head, "detached"):is_nil()
	t:expect(detached.oid):equals(s.oid)
end)

prova.test("upstream, ahead, behind and pushed follow the tracking branch as of the last fetch", { requires = NEEDS, covers = C .. "upstream" }, function(t)
	local remote = t:tempdir("remote")
	g(remote, { "init", "-q", "--bare", "-b", "main" })
	local mine = repo(t, "mine")
	write(mine, "a.txt", "a\n")
	commit_all(mine, "one")

	local alone = git.status(mine)
	t:expect(alone.upstream, "no upstream"):is_nil()
	t:expect(alone.ahead):is_nil()
	t:expect(alone.behind):is_nil()
	t:expect(alone.pushed):is_false()

	g(mine, { "remote", "add", "origin", remote })
	g(mine, { "push", "-q", "-u", "origin", "main" })
	local synced = git.status(mine)
	t:expect(synced.upstream):equals("origin/main")
	t:expect(synced.ahead):equals(0)
	t:expect(synced.behind):equals(0)
	t:expect(synced.pushed):is_true()

	local theirs = t:tempdir("theirs")
	g(theirs, { "clone", "-q", remote, "." })
	write(theirs, "b.txt", "b\n")
	commit_all(theirs, "theirs")
	g(theirs, { "push", "-q", "origin", "main" })
	write(mine, "c.txt", "c\n")
	commit_all(mine, "mine")
	t:expect(git.status(mine).behind, "before fetching"):equals(0)
	g(mine, { "fetch", "-q" })
	local diverged = git.status(mine)
	t:expect(diverged.ahead):equals(1)
	t:expect(diverged.behind):equals(1)
	t:expect(diverged.pushed):is_false()
end)

prova.test("each kind of change is listed once, with staged, unstaged and the rename's old path", { requires = NEEDS, covers = { C .. "changes", C .. "exact-paths" } }, function(t)
	local dir = repo(t, "changes")
	write(dir, "edited.txt", "1\n")
	write(dir, "staged edit.txt", "1\n")
	write(dir, "gone.txt", "1\n")
	write(dir, "old name.txt", "keep me\n")
	commit_all(dir, "base")

	write(dir, "edited.txt", "2\n")
	write(dir, "staged edit.txt", "2\n")
	g(dir, { "add", "staged edit.txt" })
	fs.remove_all(dir .. "/gone.txt")
	g(dir, { "mv", "old name.txt", "new name.txt" })
	write(dir, "added.txt", "new\n")
	g(dir, { "add", "added.txt" })
	fs.mkdir(dir .. "/sub/deeper")
	write(dir, "sub/deeper/loose\tfile.txt", "?\n")

	local s = git.status(dir)
	local c = by_path(s)
	t:expect(#s.changes, "one entry per path"):equals(6)
	t:expect(c["edited.txt"].kind):equals("modified")
	t:expect(c["edited.txt"].staged):is_false()
	t:expect(c["edited.txt"].unstaged):is_true()
	t:expect(c["staged edit.txt"].kind):equals("modified")
	t:expect(c["staged edit.txt"].staged):is_true()
	t:expect(c["staged edit.txt"].unstaged):is_false()
	t:expect(c["gone.txt"].kind):equals("deleted")
	t:expect(c["gone.txt"].unstaged):is_true()
	t:expect(c["new name.txt"].kind):equals("renamed")
	t:expect(c["new name.txt"].from):equals("old name.txt")
	t:expect(c["added.txt"].kind):equals("added")
	t:expect(c["sub/deeper/loose\tfile.txt"], "an untracked file in a new directory, by its own path"):never():is_nil()
	t:expect(c["sub/deeper/loose\tfile.txt"].kind):equals("untracked")
	t:expect(c["sub/deeper/loose\tfile.txt"].staged):is_nil()
	t:expect(s.clean):is_false()
end)

prova.test("a conflicted merge lists the path as unmerged, with git's conflict code", { requires = NEEDS, covers = C .. "changes" }, function(t)
	local dir = repo(t, "conflict")
	write(dir, "f.txt", "base\n")
	commit_all(dir, "base")
	g(dir, { "checkout", "-q", "-b", "theirs" })
	write(dir, "f.txt", "theirs\n")
	commit_all(dir, "theirs")
	g(dir, { "checkout", "-q", "main" })
	write(dir, "f.txt", "ours\n")
	commit_all(dir, "ours")
	g(dir, { "merge", "-q", "theirs" }, { may_fail = true })

	local s = git.status(dir)
	t:expect(#s.changes):equals(1)
	t:expect(s.changes[1].path):equals("f.txt")
	t:expect(s.changes[1].kind):equals("unmerged")
	t:expect(s.changes[1].conflict):equals("UU")
	t:expect(s.clean):is_false()
end)

prova.test("paths come through exact whatever the repository's own status and quoting config", { requires = NEEDS, covers = C .. "exact-paths" }, function(t)
	local dir = repo(t, "hostile")
	for k, v in pairs({ ["core.quotepath"] = "true", ["status.renames"] = "false", ["diff.renames"] = "false",
		["status.showUntrackedFiles"] = "no" }) do
		g(dir, { "config", k, v })
	end
	write(dir, "naïve résumé.txt", "x\n")
	commit_all(dir, "base")
	g(dir, { "mv", "naïve résumé.txt", "déjà vu.txt" })
	write(dir, "tab\there.txt", "u\n")

	local c = by_path(git.status(dir))
	t:expect(c["déjà vu.txt"], "non-ASCII, unquoted"):never():is_nil()
	t:expect(c["déjà vu.txt"].kind, "renames detected despite status.renames=false"):equals("renamed")
	t:expect(c["déjà vu.txt"].from):equals("naïve résumé.txt")
	t:expect(c["tab\there.txt"], "untracked listed despite showUntrackedFiles=no"):never():is_nil()
end)

prova.test("clean means nothing changed, staged, untracked or unmerged; ignored files don't count", { requires = NEEDS, covers = C .. "clean" }, function(t)
	local dir = repo(t, "clean")
	write(dir, ".gitignore", "*.log\nbuild/\n")
	write(dir, "a.txt", "a\n")
	commit_all(dir, "base")
	write(dir, "debug.log", "noise\n")
	fs.mkdir(dir .. "/build")
	write(dir, "build/out.bin", "noise\n")
	local s = git.status(dir)
	t:expect(s.clean, "only ignored files"):is_true()
	t:expect(#s.changes):equals(0)

	write(dir, "new.txt", "u\n")
	t:expect(git.status(dir).clean, "an untracked file"):is_false()
	g(dir, { "add", "new.txt" })
	t:expect(git.status(dir).clean, "a staged file"):is_false()
	commit_all(dir, "new")
	t:expect(git.status(dir).clean, "committed"):is_true()
end)
