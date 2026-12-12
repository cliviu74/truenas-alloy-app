#!/usr/bin/env bash
# Renders truenas-alloy.yaml: compose template + config.alloy embedded inline.
set -euo pipefail
cd "$(dirname "$0")"

if command -v alloy >/dev/null; then
  LOKI_URL=http://x PROMETHEUS_URL=http://x alloy validate config.alloy
fi

# '$' would be interpolated by compose; escape it as '$$'.
awk '
  FNR == NR { cfg = cfg "      " $0 "\n"; next }
  /^__CONFIG__$/ { gsub(/\$/, "$$", cfg); printf "%s", cfg; next }
  { print }
' config.alloy src/compose.template.yaml | sed 's/[[:space:]]*$//' > truenas-alloy.yaml

echo "wrote truenas-alloy.yaml"
