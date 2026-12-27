# Control for TEST-9767 of test-aai-suite-isolation.sh, never run.
one() {
  local d
  d="$(mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX")"
  DIRS+=("$d")
}
two() {
  local d; d="$(mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX")"
  LIST="$LIST $d"
}
three() {
  KEEP=$(mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX")
}
fine() {
  local d
  d="$(mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX")"
  echo "$d" >> "$REGISTRY"
}
direct() {
  DIRS+=("$(mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX")")
}
a="$(one)"; b="$(two)"; c="$(three)"; d="$(fine)"; direct
e="$(mktemp -d)"
f="$(mktemp -d /tmp/aai-x.XXXXXX)"
