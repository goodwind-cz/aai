#!/usr/bin/env bash
# Repro for review finding B1: pruneOrigin's fetch rewrites a local branch through a configured refspec
# (git opportunistic remote-tracking update). Usage: bash <this> <worktree-root>. Exit 1 = defect present.
set -u
ROOT=${1:?worktree root}
W=$(mktemp -d "${TMPDIR:-/tmp}/b1-repro.XXXXXX")
export GIT_CONFIG_GLOBAL="$W/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
: > "$W/gitconfig"
git init -q --bare -b main "$W/origin.git"
git init -q -b main "$W/seed"; echo x > "$W/seed/f"; git -C "$W/seed" add -A; git -C "$W/seed" commit -q -m s
git -C "$W/seed" branch keep; git -C "$W/seed" push -q "$W/origin.git" main keep
git clone -q "$W/origin.git" "$W/t"
git -C "$W/t" checkout -q -b keep origin/keep; echo local > "$W/t/l"; git -C "$W/t" add -A; git -C "$W/t" commit -q -m "local work"; git -C "$W/t" checkout -q main
git -C "$W/t" config --add remote.origin.fetch '+refs/heads/keep:refs/heads/keep'
before=$(git -C "$W/t" log --format=%s -1 keep)
B1_MOD="$ROOT/.aai/scripts/aai-update.mjs" B1_TARGET="$W/t" node --input-type=module -e "const { pruneOrigin } = await import(process.env.B1_MOD); pruneOrigin(process.env.B1_TARGET);"
after=$(git -C "$W/t" log --format=%s -1 keep)
echo "keep before: $before / after: $after"
rm -rf "${W:?}"
[[ "$before" == "$after" ]] || { echo "DEFECT: local branch keep was rewritten"; exit 1; }
