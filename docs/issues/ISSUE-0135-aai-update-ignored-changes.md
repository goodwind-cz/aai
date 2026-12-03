---
id: aai-update-ignored-changes
type: issue
number: 135
status: done
capability: aai-update
created: 2026-12-03
updated: 2026-12-03
links:
  pr: []
  commits: []
---

# Report changes to ignored AAI files after update

## Summary

An update can replace the vendored AAI layer and still report that it was already up to date.

## Type

Bug.

## Impact

Projects that ignore `.aai/` cannot tell from the update summary which vendored files changed.

## Current Behavior

The summary uses `git status --short`, which omits ignored files. An update from `7adfddc9` downloaded public `main`, updated the pin, and added or modified 27 files under `.aai/` while printing `Changed files: none (already up to date)`.

## Expected Behavior

The summary shows additions, modifications, and removals in `.aai/` even when Git ignores that directory. A repeat with identical vendored content can still report that it is up to date.

## Steps to Reproduce

1. Install an older AAI revision in a new Git project with `.aai/` ignored.
2. Run the normal updater against public AAI `main` and compare the vendored directory before and after the sync.

## Verification

Run a regression test with ignored files. Repeat the real public HTTPS download into an isolated temporary project with no GitHub credentials and verify the pin and reported paths against a separate filesystem inventory.

## Notes

Human time in minutes: null (autopilot default).
