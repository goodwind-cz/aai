---
id: aai-update-doctor-after-hooks
type: issue
number: 136
status: done
capability: aai-update
created: 2026-12-04
updated: 2026-12-04
links:
  pr: []
  commits: []
---

# Run Doctor after installing the update Git hooks

## Summary

An update of a fresh project reports missing Git hooks moments before the skill installs them.

## Type

Bug.

## Impact

The saved Doctor report describes an intermediate state and suggests work the same update is about to do.

## Current Behavior

The updater runs Doctor after sync, then the skill separately installs the pre-commit, reference-transaction, and pre-push hooks. An anonymous update from main reported three hook warnings that disappeared on the next run.

## Expected Behavior

Install the Git hooks after successful sync and before Doctor. Preserve the installer policy for opted-out or foreign hooks and keep its failure advisory. The Doctor report should describe the actual state after the install attempt.

## Steps to Reproduce

Install AAI in a fresh temporary Git project with no hooks, then run the updater and inspect the first saved field report.

## Verification

Prove the step order and preserve dry-run and failed-sync behavior. Run the normal updater against public AAI over anonymous HTTPS in a fresh temporary project and inspect hook evidence in its first Doctor report.

## Notes

Human time in minutes: null (autopilot default).
