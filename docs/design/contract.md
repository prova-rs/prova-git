# Contract

This document states what `prova-git` guarantees to the projects that depend on it. It is the
package's spec.

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in `proofs/` names the claims
it proves with `covers`. `prova attest` fails on a claim that no passing proof covers, and `prova
specs backfill` fails on a proof that no claim backs.

## What is proven where

Every claim is proven against real repositories that the proofs build in temporary directories with
the `git` on the machine: no network, and none of the user's git configuration (each proof's own git
commands run with `GIT_CONFIG_GLOBAL=/dev/null` and `GIT_CONFIG_NOSYSTEM=1`). They need `git`.

## The namespace

<!-- claim: namespace -->
`require("git")` returns a table with `status` and `timeouts`. `status(dir?)` reads `dir`, and
`prova.root` when it is omitted.

## One status call

<!-- claim: invocation -->
`status` runs exactly one `git status --porcelain=v2 --branch -z --untracked-files=all`, as an argv
(no shell), with a time limit (`timeouts.git`, default 30 seconds) and `GIT_OPTIONAL_LOCKS=0`, so it
takes no index lock. It passes `-c core.quotepath=false -c status.renames=true -c
status.showUntrackedFiles=all`, which outrank every config file.

<!-- claim: not-a-repo -->
A `dir` that is not inside a git work tree, or doesn't exist, raises an error naming it as not a git
work tree.

## The commit and the branch

<!-- claim: commit-and-branch -->
`oid` is the full SHA of `HEAD`, or nil before the first commit. `head` is the branch name, or nil
when `HEAD` is detached.

<!-- claim: upstream -->
`upstream`, `ahead` and `behind` are set only when the branch has an upstream: its name and how many
commits the branch is ahead of and behind it, as of the last fetch. `pushed` is true exactly when
there is an upstream and the branch is 0 ahead of it. Nothing is fetched, so `pushed` says what the
last fetch knew, not what the remote holds now.

## Changes

<!-- claim: changes -->
`changes` lists every changed path once, as `{ path, kind, staged?, unstaged?, from?, conflict? }`.
`kind` is one of `modified`, `added`, `deleted`, `typechanged`, `renamed`, `copied`, `untracked` or
`unmerged`. `staged` and `unstaged` say whether the index and the work tree differ, and are set for
every kind but `untracked` and `unmerged`. A rename has `from`, the old path. An unmerged path has
`conflict`, git's two-letter code (`UU`, `AA`, …). A rename is reported only once it is staged;
before that git sees a deleted file and an untracked one. Every untracked file is listed, not its
directory.

<!-- claim: exact-paths -->
Paths are exact, byte for byte: spaces, tabs and non-ASCII characters come through unquoted, whatever
the repository's or the user's `core.quotepath`, `status.renames` or `status.showUntrackedFiles`.

<!-- claim: clean -->
`clean` is true exactly when `changes` is empty: no tracked change, staged or not, no untracked file
and no unmerged path. Ignored files don't count, and aren't listed.
