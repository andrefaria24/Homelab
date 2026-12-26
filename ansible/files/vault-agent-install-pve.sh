#!/usr/bin/env bash
# Install a Vault Agent PKI bundle (leaf cert + CA + private key) into pveproxy.
# /etc/pve is pmxcfs, which rejects chown/chmod, so install(1) fails with
# "Operation not permitted" after copying. Use cat and verify the pair.
set -euo pipefail
if [ $# -lt 1 ]; then echo "usage: $0 BUNDLE" >&2; exit 1; fi
BUNDLE="$1"
NODE="$(hostname -s)"
DEST_DIR="/etc/pve/nodes/$NODE"
CERT_DEST="$DEST_DIR/pveproxy-ssl.pem"
KEY_DEST="$DEST_DIR/pveproxy-ssl.key"

[ -s "$BUNDLE" ] || { echo "Empty or missing bundle: $BUNDLE" >&2; exit 1; }

TMP_CERT="$(mktemp)"
TMP_KEY="$(mktemp)"
PREV_CERT="$(mktemp)"
PREV_KEY="$(mktemp)"
trap 'rm -f "$TMP_CERT" "$TMP_KEY" "$PREV_CERT" "$PREV_KEY"' EXIT

awk '/-----BEGIN CERTIFICATE-----/,/-----END CERTIFICATE-----/' "$BUNDLE" > "$TMP_CERT"
awk '/-----BEGIN .*PRIVATE KEY-----/,/-----END .*PRIVATE KEY-----/' "$BUNDLE" > "$TMP_KEY"
[ -s "$TMP_CERT" ] && [ -s "$TMP_KEY" ] || { echo "Bundle lacks certificate or key" >&2; exit 1; }
openssl x509 -in "$TMP_CERT" -noout >/dev/null
openssl pkey -in "$TMP_KEY" -noout >/dev/null

pub_of_cert() { openssl x509 -in "$1" -noout -pubkey | sha256sum | awk '{print $1}'; }
pub_of_key()  { openssl pkey -in "$1" -pubout | sha256sum | awk '{print $1}'; }

if [ "$(pub_of_cert "$TMP_CERT")" != "$(pub_of_key "$TMP_KEY")" ]; then
  echo "Refusing to install: bundle certificate and private key do not match" >&2
  exit 1
fi

HAD_CERT=0; HAD_KEY=0
if [ -s "$CERT_DEST" ]; then cat "$CERT_DEST" > "$PREV_CERT"; HAD_CERT=1; fi
if [ -s "$KEY_DEST" ]; then cat "$KEY_DEST" > "$PREV_KEY"; HAD_KEY=1; fi

restore() {
  echo "Restoring previous pveproxy certificate and key" >&2
  if [ "$HAD_KEY" = 1 ]; then cat "$PREV_KEY" > "$KEY_DEST" || true; fi
  if [ "$HAD_CERT" = 1 ]; then cat "$PREV_CERT" > "$CERT_DEST" || true; fi
}

# Skip rewrite when already installed (e.g. agent restart re-rendering same bundle).
if [ "$HAD_CERT" = 1 ] && [ "$HAD_KEY" = 1 ] \
   && cmp -s "$TMP_CERT" "$CERT_DEST" \
   && [ "$(pub_of_cert "$CERT_DEST")" = "$(pub_of_key "$KEY_DEST")" ]; then
  echo "pveproxy certificate and key already up to date"
  exit 0
fi

if ! cat "$TMP_KEY" > "$KEY_DEST"; then restore; exit 1; fi
if ! cat "$TMP_CERT" > "$CERT_DEST"; then restore; exit 1; fi

if [ "$(pub_of_cert "$CERT_DEST")" != "$(pub_of_key "$KEY_DEST")" ]; then
  echo "Installed certificate and key do not match" >&2
  restore
  exit 1
fi

systemctl reload pveproxy
echo "Installed pveproxy certificate for $NODE and reloaded pveproxy"
