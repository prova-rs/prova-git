# prova-git

A package for [Prova](https://github.com/prova-rs/prova): the local git state of the commit under
test. That's the commit, the branch, its upstream, and what's changed, read with one
`git status --porcelain=v2 --branch -z`, so a proof can tie a run to the commit CI built.

## Use it

Declare it in your project's `prova.toml` (prova 0.30.18 or later):

```toml
[dependencies]
git = { git = "https://github.com/prova-rs/prova-git", tag = "v1" }
```

Then, in a proof:

```lua
local git = require("git")

prova.test("the run is of a committed, pushed tree", { requires = { "git" } }, function(t)
  local s = git.status()                     -- prova.root
  t:expect(s.clean):is_true()
  t:expect(s.pushed):is_true()
  local image = "ghcr.io/acme/app:sha-" .. s.oid:sub(1, 7)
end)
```

## API

`git.status(dir?)` reads the work tree at `dir`, or `prova.root` when it's omitted, and returns:

| Field | |
|---|---|
| `oid` | `HEAD`'s full SHA, or nil before the first commit |
| `head` | the branch name, or nil when `HEAD` is detached |
| `upstream`, `ahead`, `behind` | the upstream (like `origin/main`) and the counts against it, as of the last fetch; only when there is an upstream |
| `pushed` | there's an upstream and the branch is 0 ahead of it |
| `clean` | nothing modified, staged, untracked or unmerged; ignored files don't count |
| `changes` | one `{ path, kind, staged?, unstaged?, from?, conflict? }` per changed path |

`kind` is `modified`, `added`, `deleted`, `typechanged`, `renamed` (with `from`), `copied` (with
`from`), `untracked` or `unmerged` (with `conflict`, git's code such as `UU`). `staged` and
`unstaged` say whether the index and the work tree differ. Every untracked file is listed by its own
path, not its directory.

A directory outside any git work tree, or one that doesn't exist, raises an error saying so.
`git.timeouts.git` (default `"30s"`) bounds the call.

## Limits

- **Nothing is fetched.** `ahead`, `behind` and `pushed` compare with the remote-tracking branch as of
  the last fetch, not with the remote right now.
- **Renames need staging.** A rename shows as `renamed` once it's staged (`git mv`, or both sides
  added). Before that, git sees a deleted file and an untracked one.

## How it reads git

One `git status --porcelain=v2 --branch -z --untracked-files=all`, run as an argv with a time limit
and `GIT_OPTIONAL_LOCKS=0`, so it takes no index lock. It also passes `-c core.quotepath=false -c
status.renames=true -c status.showUntrackedFiles=all`. Command-line settings outrank every config
file, so neither your git config nor the repository's changes what it reports. Records are split on
NUL, so paths with spaces, tabs or non-ASCII characters come through exact.

## Design

The package's contract lives in [`docs/design/contract.md`](docs/design/contract.md), declared as
Prova's spec source in `prova.toml`. Each normative statement there carries a `<!-- claim: id -->`
anchor, and each proof in `proofs/` names the claims it proves with `covers`.

The proofs build real repositories in temporary directories, covering:
- an empty repo, commits and a detached `HEAD`;
- modified, staged, deleted, renamed, added and untracked files;
- a conflicted merge;
- a bare remote that's ahead and behind;
- a repo whose own config fights the settings above;
- a directory that isn't a repo.

Their own git commands ignore your git configuration. They need only `git`.

## Develop

```bash
prova                        # run proofs/
prova package lint init.lua  # check the namespacing grammar
prova attest                 # every claim proven
prova specs backfill         # every proof backed by a claim
```

The **Test** workflow runs the self-test on every push. The **Release** workflow (dispatched
manually) tags the next version, so consumers can pin `prova-rs/prova-git@vX.Y.Z`.

MIT licensed.
