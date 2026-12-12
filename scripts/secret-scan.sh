#!/usr/bin/env bash
# StrawAlarm secret and private-data scanner.
#
# Dependency-free (bash + git + grep), no network access.
# Scans:
#   1. the working tree: tracked files plus untracked, non-ignored files;
#   2. the tree of every commit reachable from any ref (git rev-list --all),
#      so secrets that were committed and later deleted are still reported.
# Both content (text and binary files, via git grep -a) and file names are checked.
#
# Output never prints matched text. Each finding is printed as
#   FINDING rule=<rule-id> at=<commit-or-worktree>:<path>[:<line>]
# Exit codes: 0 = clean, 1 = at least one finding, 2 = usage or scanner error.
# Any git failure is an error (exit 2), never a silent pass.
#
# Set SECRET_SCAN_REPO=<dir> to scan another repository (used by the self-test).

set -u
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${SECRET_SCAN_REPO:-$SCRIPT_DIR/..}"

if ! cd "$REPO_DIR" 2>/dev/null; then
  echo "secret-scan: cannot enter repository directory" >&2
  exit 2
fi
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "secret-scan: not inside a git work tree" >&2
  exit 2
fi

# Content rules: "id<TAB>extended-regex". Matching is case-insensitive.
# Patterns use bracket classes where the literal text would otherwise match this
# file (for example /mnt[/]data, 198\.1[89]), so this file does not flag itself.
RULES=(
  "github-token	gh[pousr]_[A-Za-z0-9_]{16,}"
  "github-fine-grained-token	github_pat_[A-Za-z0-9_]{16,}"
  "aws-access-key-id	(AKIA|ASIA)[0-9A-Z]{16}"
  "private-key-block	-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY( BLOCK)?-----"
  "google-api-key	AIza[0-9A-Za-z_-]{35}"
  "generic-secret-assignment	(password|passwd|secret|token|api[ _-]?key)[\"']?[[:space:]]*[:=][[:space:]]*([\"'][^\"'[:space:]]{16,}[\"']|[A-Za-z0-9_+/=-]{20,})"
  "bearer-token	bearer[[:space:]]+[A-Za-z0-9._~+/=-]{20,}"
  "signed-url-query-value	[?&;](sig|signature|x-amz-signature|x-goog-signature)=[A-Za-z0-9%_+/=.-]{21,}"
  "private-ipv4-address	(^|[^0-9.])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|198\.1[89]\.[0-9]{1,3}\.[0-9]{1,3})([^0-9.]|$)"
  "absolute-path-mnt-data	/mnt[/]data"
  "absolute-path-root-home	/r[o]ot/"
  "absolute-path-home-user	/ho[m]e/[^/[:space:]]+/"
)

# File-name rules: "id<TAB>bash-ERE" (matched with [[ =~ ]] against the path).
# .env.example is allowed explicitly in the check below.
FILENAME_RULES=(
  "key-or-keystore-file	\\.(p12|pfx|p8|pem|key|jks|keystore|mobileprovision)$"
  "ssh-private-key-file	(^|/)id_(rsa|dsa|ecdsa|ed25519)$"
  "dotenv-file	(^|/)\\.env(\\.[^/]*)?$"
)

findings=0
errors=0
ALLOWED_DOTENV_RE='(^|/)\.env\.example$'

report() {  # report <rule> <target> <location>
  echo "FINDING rule=$1 at=$2:$3"
  findings=$((findings + 1))
}

# scan_content <target-label> <rev-or-empty>
scan_content() {
  local label="$1" rev="$2" entry rule pattern out rc p ln rest line
  for entry in "${RULES[@]}"; do
    rule="${entry%%$'\t'*}"
    pattern="${entry#*$'\t'}"
    if [ -n "$rev" ]; then
      out="$(git grep -a -i -n -E -e "$pattern" "$rev" -- . 2>/dev/null)"
    else
      out="$(git grep -a -i -n -E -e "$pattern" --untracked -- . 2>/dev/null)"
    fi
    rc=$?
    # git grep: 0 = match, 1 = no match, anything else = scanner error (fail closed).
    if [ "$rc" -gt 1 ]; then
      echo "secret-scan: git grep failed (rule=$rule, target=$label, rc=$rc)" >&2
      errors=$((errors + 1))
      continue
    fi
    [ "$rc" -eq 0 ] || continue
    while IFS= read -r line; do
      # Never echo matched content: keep only path and line number.
      if [ -n "$rev" ]; then
        rest="${line#"$rev":}"
        IFS=':' read -r p ln _ <<< "$rest"
        report "$rule" "${rev:0:12}" "$p:$ln"
      else
        IFS=':' read -r p ln _ <<< "$line"
        report "$rule" "worktree" "$p:$ln"
      fi
    done <<< "$out"
  done
}

# scan_filenames <target-label> <rev-or-empty>
scan_filenames() {
  local label="$1" rev="$2" names entry rule re path
  if [ -n "$rev" ]; then
    names="$(git ls-tree -r --name-only "$rev" 2>/dev/null)" || { echo "secret-scan: git ls-tree failed (target=$label)" >&2; errors=$((errors + 1)); return; }
  else
    names="$(git ls-files --cached --others --exclude-standard 2>/dev/null)" || { echo "secret-scan: git ls-files failed" >&2; errors=$((errors + 1)); return; }
  fi
  shopt -s nocasematch
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    for entry in "${FILENAME_RULES[@]}"; do
      rule="${entry%%$'\t'*}"
      re="${entry#*$'\t'}"
      if [[ "$path" =~ $re ]]; then
        if [ "$rule" = "dotenv-file" ] && [[ "$path" =~ $ALLOWED_DOTENV_RE ]]; then
          continue
        fi
        if [ -n "$rev" ]; then
          report "$rule" "${rev:0:12}" "$path"
        else
          report "$rule" "worktree" "$path"
        fi
      fi
    done
  done <<< "$names"
  shopt -u nocasematch
}

tracked_count="$(git ls-files | wc -l | tr -d ' ')"
if ! git ls-files >/dev/null 2>&1; then
  echo "secret-scan: git ls-files failed" >&2
  exit 2
fi

scan_content "worktree" ""
scan_filenames "worktree" ""

commit_count=0
if ! revs="$(git rev-list --all 2>&1)"; then
  echo "secret-scan: git rev-list --all failed; history cannot be scanned: $(printf '%s' "$revs" | head -n 1)" >&2
  exit 2
fi
while IFS= read -r commit; do
  [ -z "$commit" ] && continue
  commit_count=$((commit_count + 1))
  scan_content "$commit" "$commit"
  scan_filenames "$commit" "$commit"
done <<< "$revs"

rule_total=$(( ${#RULES[@]} + ${#FILENAME_RULES[@]} ))

if [ "$errors" -gt 0 ]; then
  echo "secret-scan: ERROR — $errors scanner error(s); result is not trustworthy" >&2
  exit 2
fi

if [ "$findings" -gt 0 ]; then
  echo "secret-scan: FAIL — $findings finding(s). Rotate or remove the material; see SECURITY.md." >&2
  exit 1
fi

echo "secret-scan: PASS — tracked files: $tracked_count; commits scanned (rev-list --all): $commit_count; rules: $rule_total"
exit 0
