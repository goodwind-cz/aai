#!/usr/bin/env bash
# Repro (code review, overview-project-identity-from-folder): a remote URL that
# carries userinfo but no repository path is classified hosted by
# parseRemoteUrl, and its password reaches the published project name.
# Spec D2: "A hosted URL has userinfo (user[:password]@) removed before
# anything else, a non-empty host and at least one path segment" - after the
# userinfo is removed, https://github.com/ has no path segment, so it must not
# be hosted. Exit 1 = defect present, exit 0 = fixed.
# Usage: bash docs/ai/reviews/repro-overview-identity-userinfo-pathless-remote.sh [repo-root]
set -euo pipefail
ROOT="${1:-$(cd "$(dirname "$0")/../../.." && pwd)}"
case "$ROOT" in /*) ;; *) echo "repo root must be absolute" >&2; exit 2 ;; esac
TMP="$(mktemp -d "${TMPDIR:-/tmp}/repro-identity.XXXXXX")"
trap 'rm -rf "${TMP:?}"' EXIT
D="$TMP/p/repo"
mkdir -p "$D/docs/ai"
git -C "$D" init -q
git -C "$D" remote add origin 'https://user:s3cr3t@github.com/'
(cd "$D" && node "$ROOT/.aai/scripts/generate-overview.mjs" --data-only >/dev/null 2>&1)
(cd "$D" && node "$ROOT/.aai/scripts/generate-factory-report.mjs" --data-only >/dev/null 2>&1)
ov="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).project)' "$D/docs/ai/overview-data.json")"
fr="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).project)' "$D/docs/ai/factory-report-data.json")"
unit="$(node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { parseRemoteUrl } = await import(pathToFileURL(process.argv[1]).href);
console.log(JSON.stringify(parseRemoteUrl("https://user:s3cr3t@github.com:443")));
' "$ROOT/.aai/scripts/lib/project-identity.mjs")"
echo "overview project:       $ov"
echo "factory-report project: $fr"
echo "parseRemoteUrl(https://user:s3cr3t@github.com:443): $unit"
if printf '%s\n%s\n%s\n' "$ov" "$fr" "$unit" | grep -qF 's3cr3t'; then
  echo "DEFECT: remote password published as project identity"
  exit 1
fi
echo "OK: no userinfo in published identity"
