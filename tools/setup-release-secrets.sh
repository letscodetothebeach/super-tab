#!/usr/bin/env bash
# Owner setup for Super Tab release signing, run on q14m with the 1Password app unlocked
# (Settings > Developer > "Integrate with 1Password CLI" on). Secrets are typed into hidden prompts or read
# from files you name; they never go into argv, shell history, the repo or this terminal's output.
#
# Without a checkout:
#   gh api repos/letscodetothebeach/super-tab/contents/tools/setup-release-secrets.sh \
#     -H 'Accept: application/vnd.github.raw' > /tmp/st-setup.sh && bash /tmp/st-setup.sh all
#
# Subcommands (run `all` once, or one at a time):
#   vault                          create the vault SuperTabRelease if it does not exist
#   cert [P12]                     store the Developer ID Application identity (.p12 export) and its password
#   notary [P8] [KEY_ID] [ISSUER]  store the App Store Connect API key (.p8) and its key ID and issuer ID
#   service-account [HOST...]      create the read-only service account "Super Tab Release" and install its
#                                  token on each build HOST (default: qmini2) and in this Mac's Keychain
#   push-token HOST...             copy the token from this Mac's Keychain to more build hosts
#   check [HOST...]                on each HOST: the token is there and can read the vault
#   all                            vault, cert, notary, service-account
#
# What each step needs from you:
#   cert:   Keychain Access > My Certificates > "Developer ID Application: …" > right-click > Export… > .p12,
#           with a password. (Create the certificate at developer.apple.com > Certificates if you have none.)
#   notary: App Store Connect > Users and Access > Integrations > Team Keys > "+" (role Developer),
#           download AuthKey_<KEYID>.p8 (only once), note the Key ID and the Issuer ID above the table.
set -euo pipefail

VAULT="${SUPERTAB_OP_VAULT:-SuperTabRelease}"
SA_NAME="Super Tab Release"
KEYCHAIN_SERVICE="super-tab-release-op"
REMOTE_TOKEN_FILE='~/.config/super-tab-release/op-token'
DEFAULT_HOSTS=(qmini2)

tty_in() { if [ -r /dev/tty ]; then cat </dev/tty; else cat; fi; }
ask() { local prompt="$1" var; printf '%s' "$prompt" >/dev/tty; IFS= read -r var </dev/tty; printf '%s' "$var"; }
ask_secret() { local prompt="$1" var; printf '%s' "$prompt" >/dev/tty; IFS= read -rs var </dev/tty; printf '\n' >/dev/tty; printf '%s' "$var"; }
need_op() {
  command -v op >/dev/null || { echo "Install the 1Password CLI first: brew install --cask 1password-cli" >&2; exit 69; }
  op whoami >/dev/null 2>&1 || op signin >/dev/null || { echo "1Password CLI is not signed in: unlock the app and allow the CLI" >&2; exit 77; }
}
item_exists() { op item get "$1" --vault "$VAULT" >/dev/null 2>&1; }
confirm_replace() {
  if item_exists "$1"; then
    case "$(ask "\"$1\" already exists in $VAULT. Replace it? [y/N] ")" in
      y|Y) op item delete "$1" --vault "$VAULT" --archive ;;
      *) echo "kept \"$1\""; return 1 ;;
    esac
  fi
}
# Create an item from a JSON template written to a private temp file (keeps values out of argv).
create_from_template() {
  local tmp; tmp="$(mktemp -d)"; chmod 700 "$tmp"
  cat > "$tmp/item.json"
  op item create --vault "$VAULT" --template "$tmp/item.json" >/dev/null
  rm -rf "$tmp"
}
json_str() { python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'; }

cmd_vault() {
  need_op
  if op vault get "$VAULT" >/dev/null 2>&1; then echo "vault $VAULT exists"; return; fi
  op vault create "$VAULT" --description "Super Tab release signing: Developer ID certificate, notarisation key" >/dev/null
  echo "created vault $VAULT"
}

cmd_cert() {
  need_op
  local p12="${1:-}"
  [ -n "$p12" ] || p12="$(ask "Path to the Developer ID .p12 export: ")"
  p12="${p12/#\~/$HOME}"
  [ -f "$p12" ] || { echo "no such file: $p12" >&2; exit 66; }
  local pass; pass="$(ask_secret "Password of that .p12 (hidden): ")"
  # Check the password before storing anything.
  openssl pkcs12 -in "$p12" -passin fd:3 -nokeys -legacy 3<<<"$pass" >/dev/null 2>&1 \
    || openssl pkcs12 -in "$p12" -passin fd:3 -nokeys 3<<<"$pass" >/dev/null 2>&1 \
    || { echo "the password does not open $p12" >&2; exit 65; }
  if confirm_replace "Developer ID Certificate"; then
    op document create "$p12" --vault "$VAULT" --title "Developer ID Certificate" --file-name "developer-id.p12" >/dev/null
    echo "stored Developer ID Certificate"
  fi
  if confirm_replace "Developer ID Certificate Password"; then
    create_from_template <<EOF
{"title": "Developer ID Certificate Password", "category": "PASSWORD",
 "fields": [{"id": "password", "type": "CONCEALED", "purpose": "PASSWORD", "label": "password",
             "value": $(printf '%s' "$pass" | json_str)}]}
EOF
    echo "stored Developer ID Certificate Password"
  fi
  unset pass
}

cmd_notary() {
  need_op
  local p8="${1:-}" key_id="${2:-}" issuer="${3:-}"
  [ -n "$p8" ] || p8="$(ask "Path to AuthKey_<KEYID>.p8: ")"
  p8="${p8/#\~/$HOME}"
  [ -f "$p8" ] || { echo "no such file: $p8" >&2; exit 66; }
  if [ -z "$key_id" ]; then
    key_id="$(basename "$p8" | sed -n 's/^AuthKey_\([A-Z0-9]*\)\.p8$/\1/p')"
    [ -n "$key_id" ] || key_id="$(ask "Key ID: ")"
  fi
  [ -n "$issuer" ] || issuer="$(ask "Issuer ID (UUID above the keys table): ")"
  if confirm_replace "App Store Connect API Key"; then
    op document create "$p8" --vault "$VAULT" --title "App Store Connect API Key" --file-name "AuthKey_${key_id}.p8" >/dev/null
    op item edit "App Store Connect API Key" --vault "$VAULT" "key_id[text]=$key_id" "issuer_id[text]=$issuer" >/dev/null
    echo "stored App Store Connect API Key (key $key_id)"
  fi
}

keychain_store() { # token on stdin -> this Mac's login Keychain, through `security -i` so it is not in argv
  local token; token="$(cat)"
  printf 'add-generic-password -U -a "%s" -s "%s" -l "%s" -w "%s"\n' "$USER" "$KEYCHAIN_SERVICE" "Super Tab release (1Password service account)" "$token" \
    | security -i >/dev/null
}

push_token_to() { # token on stdin -> HOST file (mode 600) and, if the login Keychain is unlocked there, its Keychain
  local host="$1" token; token="$(cat)"
  printf '%s' "$token" | ssh -o BatchMode=yes "$host" \
    "umask 077; mkdir -p ~/.config/super-tab-release && cat > $REMOTE_TOKEN_FILE"
  printf 'add-generic-password -U -a "$USER" -s "%s" -l "%s" -w "%s"\n' "$KEYCHAIN_SERVICE" "Super Tab release (1Password service account)" "$token" \
    | ssh -o BatchMode=yes "$host" 'security -i >/dev/null 2>&1' \
    && echo "$host: token in Keychain and $REMOTE_TOKEN_FILE" \
    || echo "$host: token in $REMOTE_TOKEN_FILE (Keychain was locked over ssh; the file is enough)"
}

cmd_service_account() {
  need_op
  local hosts=("$@"); [ ${#hosts[@]} -gt 0 ] || hosts=("${DEFAULT_HOSTS[@]}")
  if security find-generic-password -s "$KEYCHAIN_SERVICE" >/dev/null 2>&1; then
    echo "A token is already in this Mac's Keychain ($KEYCHAIN_SERVICE). To reuse it: $0 push-token ${hosts[*]}"
    case "$(ask "Create a new service account anyway (revoke the old one in 1Password afterwards)? [y/N] ")" in y|Y) ;; *) return ;; esac
  fi
  local token
  token="$(op service-account create "$SA_NAME" --vault "$VAULT:read_items" --raw)"
  [ -n "$token" ] || { echo "service account creation returned no token" >&2; exit 1; }
  printf '%s' "$token" | keychain_store
  echo "created service account \"$SA_NAME\" (read_items on $VAULT); token in this Mac's Keychain"
  for h in "${hosts[@]}"; do printf '%s' "$token" | push_token_to "$h"; done
  unset token
}

cmd_push_token() {
  [ $# -gt 0 ] || set -- "${DEFAULT_HOSTS[@]}"
  local token; token="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -w)" \
    || { echo "no token in this Mac's Keychain: run service-account first" >&2; exit 77; }
  for h in "$@"; do printf '%s' "$token" | push_token_to "$h"; done
  unset token
}

cmd_check() {
  [ $# -gt 0 ] || set -- "${DEFAULT_HOSTS[@]}"
  for h in "$@"; do
    ssh -o BatchMode=yes "$h" "PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; \
      t=\$(security find-generic-password -s $KEYCHAIN_SERVICE -w 2>/dev/null || cat $REMOTE_TOKEN_FILE 2>/dev/null); \
      [ -n \"\$t\" ] || { echo '$h: no token'; exit 1; }; \
      command -v op >/dev/null || { echo '$h: op not installed (brew install --cask 1password-cli)'; exit 1; }; \
      OP_SERVICE_ACCOUNT_TOKEN=\"\$t\" op item list --vault '$VAULT' --format json | python3 -c 'import json,sys; print(\"$h: vault readable, items:\", \", \".join(sorted(i[\"title\"] for i in json.load(sys.stdin))))'" \
      || true
  done
}

case "${1:-}" in
  vault) shift; cmd_vault "$@" ;;
  cert) shift; cmd_cert "$@" ;;
  notary) shift; cmd_notary "$@" ;;
  service-account) shift; cmd_service_account "$@" ;;
  push-token) shift; cmd_push_token "$@" ;;
  check) shift; cmd_check "$@" ;;
  all) shift; cmd_vault; cmd_cert; cmd_notary; cmd_service_account "$@"; cmd_check "$@" ;;
  *) sed -n '2,27p' "$0" >&2; exit 64 ;;
esac
