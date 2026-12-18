#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
root="$HOME/Library/Application Support/LieDetector/runtime"
mkdir -p "$root/bin"
# Copy-on-write clones keep runtime dependencies out of protected Desktop paths.
for dir in .venv .voices; do
  if [[ ! -d "$root/$dir" ]]; then cp -cR "$dir" "$root/$dir"; fi
done
cp -c node_modules/@openai/codex-darwin-*/vendor/*/bin/codex "$root/bin/codex"
cp interview.py sound.py agent.py worker.py app.py "$root/"
printf %s "$root"
