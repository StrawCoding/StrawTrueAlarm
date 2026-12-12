#!/usr/bin/env bash
# Self-test for scripts/secret-scan.sh.
#
# Creates throwaway git repositories under mktemp and never touches the
# caller's repository. Every fake secret or private value is assembled at
# runtime from string fragments, so this file contains no secret-looking or
# private-looking literal of its own (the scanner runs over this file too).
#
# Positive cases must exit 1 and report the expected rule id:
#   P-gh        GitHub token in tracked text file
#   P-history   GitHub token committed, then deleted (history scan)
#   P-aws       AWS access key id
#   P-google    Google API key
#   P-pem       RSA private key header
#   P-pgp       PGP private key block header
#   P-generic   password assignment with a long value (special characters)
#   P-bearer    bearer token in an Authorization header
#   P-sig       signed URL query value (sig=, >20 chars)
#   P-ip10      RFC1918 class A private address
#   P-ip198     RFC 2544 benchmarking range address (upper half)
#   P-mnt       absolute path under the Hermes data mount
#   P-root      absolute path under the root user home
#   P-home      absolute path under a generic home directory
#   P-binary    GitHub token inside a binary file (git grep -a)
#   P-filename  private key file name (.p12) with harmless content
#   P-dotenv    .env file name
#   P-pat       fine-grained GitHub token prefix
#   P-ssh       SSH private key file name
#   P-upper     key file name with upper-case extension (case-insensitive)
# Negative cases must exit 0:
#   N-clean     ordinary repository content
#   N-short     short values that must not trigger
#   N-example   .env.example is allowed
# Fail-closed case must exit 2:
#   F-broken    a ref pointing at a missing object makes rev-list fail

set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCANNER="$SELF_DIR/../secret-scan.sh"

if [ ! -f "$SCANNER" ]; then
  echo "selftest: scanner not found at $SCANNER" >&2
  exit 2
fi

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/secret-scan-selftest.XXXXXX")" || exit 2
trap 'rm -rf "$TMP_ROOT"' EXIT

# Fake material, built at runtime only.
FAKE_GH="gh""p_$(printf 'Q%.0s' $(seq 1 36))"
FAKE_AWS="AK""IA$(printf 'B%.0s' $(seq 1 16))"
FAKE_GOOGLE="AI""za$(printf 'Z%.0s' $(seq 1 35))"
FAKE_PEM="-----BEG""IN RSA PRIVATE KEY-----"
FAKE_PGP="-----BEG""IN PGP PRIVATE KEY BLOCK-----"
FAKE_SIG="https://fixture.invalid/obj?Expires=1&sig=$(printf 'S%.0s' $(seq 1 30))"
FAKE_IP10="$(printf '%s.0.0.7' 10)"
FAKE_IP198="$(printf '%s.19.4.7' 198)"
FAKE_MNT="/mn""t/data/strawalarm-fixture"
FAKE_ROOT="/ro""ot/fixture/"
FAKE_HOME="/ho""me/fixture-user/project"
FAKE_PAT="github""_pat_$(printf 'X%.0s' $(seq 1 22))"

pass=0
fail=0

new_repo() {
  local dir="$TMP_ROOT/$1"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.email "selftest@example.invalid"
  git -C "$dir" config user.name "secret-scan selftest"
  git -C "$dir" config commit.gpgsign false
  printf '%s' "$dir"
}

commit_all() {
  git -C "$1" add -A
  git -C "$1" commit -q -m "$2"
}

run_scanner() {
  # $1 = repo dir; output captured in $TMP_ROOT/last.out
  SECRET_SCAN_REPO="$1" bash "$SCANNER" >"$TMP_ROOT/last.out" 2>&1
  return $?
}

record() {
  # $1 = case id, $2 = ok (0/1), $3 = description
  if [ "$2" -eq 0 ]; then
    echo "PASS $1 — $3"
    pass=$((pass + 1))
  else
    echo "FAIL $1 — $3"
    sed 's/^/    | /' "$TMP_ROOT/last.out"
    fail=$((fail + 1))
  fi
}

# positive <case-id> <rule-id> <relative-path> <content>
positive() {
  local id="$1" rule="$2" file="$3" content="$4" d rc ok=0
  d="$(new_repo "$id")"
  mkdir -p "$(dirname "$d/$file")"
  printf '%s\n' "$content" >"$d/$file"
  commit_all "$d" "fixture $id"
  run_scanner "$d"; rc=$?
  [ "$rc" -eq 1 ] || ok=1
  grep -q "rule=$rule " "$TMP_ROOT/last.out" || ok=1
  record "$id" "$ok" "expect exit 1 and rule=$rule"
}

# negative <case-id> <relative-path> <content>
negative() {
  local id="$1" file="$2" content="$3" d rc ok=0
  d="$(new_repo "$id")"
  mkdir -p "$(dirname "$d/$file")"
  printf '%s\n' "$content" >"$d/$file"
  commit_all "$d" "fixture $id"
  run_scanner "$d"; rc=$?
  [ "$rc" -eq 0 ] || ok=1
  record "$id" "$ok" "expect exit 0"
}

# --- positive cases -------------------------------------------------------
positive P-gh       github-token            config.txt        "token_example = \"$FAKE_GH\""
positive P-aws      aws-access-key-id       app/aws.env       "key_id = $FAKE_AWS"
positive P-google   google-api-key          app/google.txt    "client = $FAKE_GOOGLE"
positive P-pem      private-key-block       keys/readme.txt   "$FAKE_PEM"
positive P-pgp      private-key-block       keys/pgp.txt      "$FAKE_PGP"
positive P-generic  generic-secret-assignment docs/notes.md   "password = \"Hunter!Pass#2026-Long\$Value\""
positive P-bearer   bearer-token            docs/http.md      "Authorization: Bearer $(printf 'T%.0s' $(seq 1 24))"
positive P-sig      signed-url-query-value  docs/link.md     "$FAKE_SIG"
positive P-ip10     private-ipv4-address    docs/host.md      "host=$FAKE_IP10"
positive P-ip198    private-ipv4-address    docs/bench.md     "host=$FAKE_IP198"
positive P-mnt      absolute-path-mnt-data  notes.md          "workdir=$FAKE_MNT"
positive P-root     absolute-path-root-home notes2.md         "workdir=$FAKE_ROOT"
positive P-home     absolute-path-home-user notes3.md         "workdir=$FAKE_HOME"
positive P-filename key-or-keystore-file    deploy/signing.p12 "placeholder"
positive P-dotenv   dotenv-file             config/.env       "PLACEHOLDER=1"
positive P-pat      github-fine-grained-token docs/pat.md     "token_ref = $FAKE_PAT"
positive P-ssh      ssh-private-key-file    keys/id_ed25519   "placeholder"
positive P-upper    key-or-keystore-file    deploy/SIGNING.P12 "placeholder"

# P-history: token committed, then removed from HEAD.
d="$(new_repo P-history)"
printf 'value = "%s"\n' "$FAKE_GH" >"$d/leak.txt"
commit_all "$d" "add leak"
rm "$d/leak.txt"
printf 'clean\n' >"$d/readme.txt"
commit_all "$d" "remove leak"
run_scanner "$d"; rc=$?
ok=0; [ "$rc" -eq 1 ] || ok=1; grep -q 'rule=github-token ' "$TMP_ROOT/last.out" || ok=1
record P-history "$ok" "token removed from HEAD but present in history is detected"

# P-binary: token inside a file containing a NUL byte.
d="$(new_repo P-binary)"
printf '\0\1\2binary-prefix\n%s\n' "$FAKE_GH" >"$d/blob.dat"
commit_all "$d" "binary fixture"
run_scanner "$d"; rc=$?
ok=0; [ "$rc" -eq 1 ] || ok=1; grep -q 'rule=github-token ' "$TMP_ROOT/last.out" || ok=1
record P-binary "$ok" "token inside a binary file is detected (not silently skipped)"

# --- negative cases -------------------------------------------------------
d="$(new_repo N-clean)"
mkdir -p "$d/docs"
printf '# Sample\n\nPlain documentation with no credentials.\n' >"$d/docs/sample.md"
printf '{ "name": "sample", "version": "1.0.0" }\n' >"$d/package.json"
commit_all "$d" "clean content"
run_scanner "$d"; rc=$?
ok=0; [ "$rc" -eq 0 ] || ok=1
record N-clean "$ok" "clean repository passes (exit 0)"

negative N-short docs/words.txt "$(printf 'ghp_short\ntoken=abc\npassword: none\nbearer short\n')"
negative N-example .env.example "PLACEHOLDER_ONLY=1"

# --- fail-closed case -----------------------------------------------------
d="$(new_repo F-broken)"
printf 'clean\n' >"$d/readme.txt"
commit_all "$d" "clean"
printf '%s\n' "0000000000000000000000000000000000000001" >"$d/.git/refs/heads/broken"
run_scanner "$d"; rc=$?
ok=0; [ "$rc" -eq 2 ] || ok=1
record F-broken "$ok" "broken ref makes the scan fail closed (exit 2), never PASS"

echo "selftest summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
