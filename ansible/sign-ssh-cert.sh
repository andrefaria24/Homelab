#!/usr/bin/env bash
# Sign an SSH public key with Vault SSH secrets engine (ssh-client-signer/sign/ansible).
# Usage: VAULT_TOKEN=... ./ansible/sign-ssh-cert.sh [~/.ssh/id_ed25519] [your-username]
set -euo pipefail

KEY_PATH="${1:-$HOME/.ssh/id_ed25519}"
PRINCIPAL="${2:-faria135}"
VAULT_ADDR="${VAULT_ADDR:-https://vault.local.andrecfaria.com}"
VAULT_SSH_ROLE="${VAULT_SSH_ROLE:-ansible}"

if [ -z "${VAULT_TOKEN:-}" ] && [ -f "$HOME/.vault-token" ]; then
  VAULT_TOKEN="$(cat "$HOME/.vault-token")"
fi

if [ -z "${VAULT_TOKEN:-}" ]; then
  echo "Error: VAULT_TOKEN is not set and ~/.vault-token not found." >&2
  exit 1
fi

if [ ! -f "${KEY_PATH}.pub" ]; then
  echo "Error: Public key not found at ${KEY_PATH}.pub" >&2
  exit 1
fi

PUB_KEY="$(cat "${KEY_PATH}.pub")"
CERT_PATH="${KEY_PATH}-cert.pub"

SIGNED_KEY="$(curl -fsSL -X POST \
  -H "X-Vault-Token: ${VAULT_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$(jq -nc --arg pk "$PUB_KEY" --arg vp "$PRINCIPAL" '{public_key: $pk, valid_principals: $vp}')" \
  "${VAULT_ADDR}/v1/ssh-client-signer/sign/${VAULT_SSH_ROLE}" | jq -r '.data.signed_key')"

if [ -z "$SIGNED_KEY" ] || [ "$SIGNED_KEY" = "null" ]; then
  echo "Error: Vault did not return a signed SSH certificate." >&2
  exit 1
fi

printf '%s\n' "$SIGNED_KEY" > "$CERT_PATH"
chmod 0644 "$CERT_PATH"
echo "Wrote Vault-signed SSH certificate to $CERT_PATH (principal: $PRINCIPAL)"
ssh-keygen -L -f "$CERT_PATH" | grep -E "Valid:|Principals:|Signing CA:" || true
