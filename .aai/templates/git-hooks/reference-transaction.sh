#!/bin/sh
# AAI:REF-GUARD -- refuses a refs/heads/main ref update unless AAI_GIT_WRITE=1, except
# one intake-only commit (docs/specs/SPEC-DRAFT-spec-intake-push-to-main.md D4).
# Installed by .aai/scripts/install-pre-commit-hook.sh or .ps1 from .aai/templates/git-hooks/.
# A git reference-transaction hook: it fires for EVERY ref update in this repository, from
# any process. See docs/specs/SPEC-0156-spec-agent-shell-can-write-the-shipping-repo.md.

aai_state="$1"
if [ "$aai_state" != "prepared" ]; then
  exit 0
fi
aai_guarded=0
while read -r aai_line_old aai_line_new aai_ref; do
  if [ "$aai_ref" = "refs/heads/main" ]; then
    aai_guarded=$((aai_guarded + 1)); aai_old="$aai_line_old"; aai_new="$aai_line_new"
  fi
done
[ "$aai_guarded" = "0" ] && exit 0; if [ "$AAI_GIT_WRITE" = "1" ]; then exit 0; fi
# intake-doc-guard.mjs judges one intake-only fast-forward if .aai is tracked in old main, no .aai path (any case) changes,
# the checkout equals old on tracked .aai paths, no symlink below. Guards accidents, not a deliberate local setup.
aai_top="$(git rev-parse --show-toplevel 2>/dev/null)"; aai_guard="$aai_top/.aai/scripts/intake-doc-guard.mjs"
if [ "$aai_guarded" = "1" ] && [ -f "$aai_guard" ] && command -v node >/dev/null 2>&1 &&
  [ ! -L "$aai_top/.aai" ] && [ ! -L "$aai_top/.aai/scripts" ] && [ ! -L "$aai_top/.aai/scripts/lib" ] && [ ! -L "$aai_guard" ] &&
  [ "$(git cat-file -t "$aai_old:.aai" 2>/dev/null)" = tree ] && git diff --quiet "$aai_old" -- ':(top,icase).aai' 2>/dev/null &&
  git diff --quiet "$aai_old" "$aai_new" -- ':(top,icase).aai' 2>/dev/null; then
  if aai_ok="$(node "$aai_guard" --ref-update "$aai_old" "$aai_new" 2>/dev/null)"; then
    echo "AAI:REF-GUARD allowed an intake-only refs/heads/main update (${aai_ok##* })" >&2
    exit 0
  fi
fi
cat >&2 <<'AAI_REF_GUARD_MSG'
AAI:REF-GUARD refused this refs/heads/main update.
  Guard:  git reference-transaction hook, marker AAI:REF-GUARD.
  Reason: a write to refs/heads/main must be a deliberate, narrow exception,
          never an ambient default (agent-shell-can-write-the-shipping-repo).
  Fix:    re-run this ONE command with AAI_GIT_WRITE=1 set.
            POSIX shell:  AAI_GIT_WRITE=1 git commit ...
            PowerShell:   pwsh -NoProfile -Command '$env:AAI_GIT_WRITE=1; git commit ...'
  Uninstall this guard: bash .aai/scripts/install-pre-commit-hook.sh --uninstall
            (PowerShell: pwsh .aai/scripts/install-pre-commit-hook.ps1 -Uninstall)
AAI_REF_GUARD_MSG
exit 1
