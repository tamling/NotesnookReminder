#!/bin/bash
# Einmalige Anmeldung an deinem Notesnook-Server. Das Passwort wird nicht gespeichert.
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
pkill -x NotesnookReminder 2>/dev/null && sleep 2 || true
SERVER="${SERVER:-}"
if [ -z "$SERVER" ]; then read -r -p "Notesnook-Server (z. B. https://mein-server): " SERVER; fi
SERVER="${SERVER%/}"
case "$SERVER" in https://?*) ;; *) echo "Fehler: Die Adresse muss mit https:// beginnen." >&2; exit 1 ;; esac
node --use-system-ca "$HELPER/dist/cli.js" login \
  --api "$SERVER:5264" --auth "$SERVER:8264" --sse "$SERVER:7264" --monograph "$SERVER:6264"
open /Applications/NotesnookReminder.app
