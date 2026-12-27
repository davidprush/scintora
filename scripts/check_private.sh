#!/bin/bash
# Fails when something of a private system is in the files or the history: home folders, addresses, keys or names.
# More names to look for, one per line, can be kept outside the repository: SCINTORA_PRIVATE_NAMES=/path/to/list
set -uo pipefail
cd "$(dirname "$0")/.."
bad=0
look() { # what, pattern, allowed
  local hits; hits="$( { git grep -nIE "$2" -- . ':!LICENSES' ':!scripts/check_private.sh'; git ls-files -o --exclude-standard -z | xargs -0 grep -nIE "$2" /dev/null 2>/dev/null | grep -v '^LICENSES/\|^scripts/check_private.sh'; git log --all -p --format='%an %ae %cn %ce %B' -- . ':!LICENSES' ':!scripts/check_private.sh' 2>/dev/null | grep -nIE "$2"; } | grep -vE "$3" | head -20)"
  if [ -n "$hits" ]; then echo "== $1"; echo "$hits"; bad=1; fi
}
look "Home folders" '/(Users|home)/[A-Za-z0-9._-]+' '^$'
look "IPv4 addresses" '(^|[^0-9.])((25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])([^0-9.]|$)' '127\.0\.0\.1|§'
look "Keys and tokens" 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30}|AKIA[0-9A-Z]{16}|id_ed25519|id_rsa' '^$'
look "Mail addresses" '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' 'users\.noreply\.github\.com'
if [ -n "${SCINTORA_PRIVATE_NAMES:-}" ]; then while IFS= read -r n; do [ -n "$n" ] && look "A private name" "$n" '^$'; done < "$SCINTORA_PRIVATE_NAMES"; fi
[ $bad = 0 ] && echo "Nothing private was found."; exit $bad
