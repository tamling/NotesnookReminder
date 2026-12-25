#!/bin/bash
# Prüft die Reminder-Logik ohne Server. Aufruf: bash tests/run.sh [Pfad zu tsc]
set -euo pipefail
cd "$(dirname "$0")/.."
TSC="${1:-npx --yes -p typescript@5 tsc}"
$TSC --strict --target ES2022 --module NodeNext --moduleResolution NodeNext --outDir build helper/reminder-logic.ts helper/reminder-session.ts
echo '{"type":"module"}' > build/package.json
node --test tests/logic.test.mjs
