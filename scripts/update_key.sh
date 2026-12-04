#!/usr/bin/env bash
# Creates the Ed25519 key that signs RMetronome's updates, once, and keeps it in the
# login Keychain. Prints only the public key (it goes into UpdateManager.publicKey).
# Losing the private key means installed copies can no longer be updated in place.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="RMetronome update signing key"
ACCOUNT="r-metronome"

cd "$ROOT_DIR"
swift build -c release --product r-metronome-sign >/dev/null
SIGN="$(swift build -c release --show-bin-path)/r-metronome-sign"

if security find-generic-password -a "$ACCOUNT" -s "$SERVICE" >/dev/null 2>&1; then
    echo "The signing key already exists in the Keychain. Public key:"
    security find-generic-password -a "$ACCOUNT" -s "$SERVICE" -w | "$SIGN" public
    exit 0
fi

PAIR="$("$SIGN" generate)"
security add-generic-password -a "$ACCOUNT" -s "$SERVICE" -l "$SERVICE" -T /usr/bin/security -w "$(sed -n 1p <<<"$PAIR")"
echo "Created \"$SERVICE\" in the login Keychain. Public key:"
sed -n 2p <<<"$PAIR"
