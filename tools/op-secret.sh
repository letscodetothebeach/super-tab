#!/usr/bin/env bash
# Read Super Tab release secrets from 1Password with a read-only service account.
#
# The service account token is looked up, in order:
#   1. OP_SERVICE_ACCOUNT_TOKEN in the environment
#   2. the login Keychain item  service=super-tab-release-op
#   3. the file ~/.config/super-tab-release/op-token (mode 600)
# It is handed only to the `op` process and never printed.
#
# Usage (sourced or run):
#   tools/op-secret.sh check                       # token found and the vault is readable
#   tools/op-secret.sh read 'op://VAULT/ITEM/FIELD' # print one field to stdout
#   tools/op-secret.sh document ITEM OUT_FILE        # save a document item to OUT_FILE (mode 600)
#
# Vault name: SUPERTAB_OP_VAULT (default SuperTabRelease).
set -euo pipefail

SUPERTAB_OP_VAULT="${SUPERTAB_OP_VAULT:-SuperTabRelease}"
KEYCHAIN_SERVICE="super-tab-release-op"
TOKEN_FILE="${HOME}/.config/super-tab-release/op-token"

op_token() {
  if [ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ]; then printf '%s' "$OP_SERVICE_ACCOUNT_TOKEN"; return 0; fi
  local t
  if t="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -w 2>/dev/null)" && [ -n "$t" ]; then
    printf '%s' "$t"; return 0
  fi
  if [ -r "$TOKEN_FILE" ]; then tr -d '\n' < "$TOKEN_FILE"; return 0; fi
  return 1
}

have_op_token() { op_token >/dev/null 2>&1; }

op_sa() {
  command -v op >/dev/null || { echo "op-secret: 1Password CLI (op) is not installed: brew install --cask 1password-cli" >&2; return 69; }
  local token
  token="$(op_token)" || { echo "op-secret: no service account token (env, Keychain '$KEYCHAIN_SERVICE' or $TOKEN_FILE)" >&2; return 77; }
  OP_SERVICE_ACCOUNT_TOKEN="$token" op "$@"
}

main() {
  case "${1:-}" in
    check)
      op_sa vault get "$SUPERTAB_OP_VAULT" --format json >/dev/null
      echo "op-secret: service account can read vault $SUPERTAB_OP_VAULT"
      ;;
    read)
      [ $# -eq 2 ] || { echo "usage: op-secret.sh read op://VAULT/ITEM/FIELD" >&2; exit 64; }
      op_sa read --no-newline "$2"
      ;;
    document)
      [ $# -eq 3 ] || { echo "usage: op-secret.sh document ITEM OUT_FILE" >&2; exit 64; }
      ( umask 077; op_sa document get "$2" --vault "$SUPERTAB_OP_VAULT" --out-file "$3" --force >/dev/null )
      ;;
    *)
      sed -n '2,15p' "$0" >&2; exit 64 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
