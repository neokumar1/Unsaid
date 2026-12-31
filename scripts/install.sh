#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

osascript -e 'if application id "io.github.neokumar1.Unsaid" is running then tell application id "io.github.neokumar1.Unsaid" to quit' >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Unsaid || break; sleep 0.3; done
rm -rf /Applications/Unsaid.app
ditto build/Unsaid.app /Applications/Unsaid.app
# Now and then macOS is still busy with the old one.
open /Applications/Unsaid.app 2>/dev/null || { sleep 1; open /Applications/Unsaid.app; }
echo "Installed. Unsaid is in your Applications folder."
