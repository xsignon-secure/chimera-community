#!/bin/sh
# Builds Bifrost with plugin support, and the Chimera plugin, from the same Bifrost source.
#   sh build.sh <bifrost-source> [output-dir]
# <bifrost-source> is a checkout of github.com/maximhq/bifrost at the release you run, e.g.
#   git clone --depth 1 --branch transports/v2.9.2 https://github.com/maximhq/bifrost
# Go plugins load only into a binary built from the same source with the same Go version and flags, so build
# both here (Bifrost's published images are statically linked and cannot load plugins). Needs Go and a C compiler.
set -eu
SRC="$(cd "$1" && pwd)"
OUT="$(mkdir -p "${2:-out}" && cd "${2:-out}" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
export GOWORK=off CGO_ENABLED=1
cd "$SRC/transports"
[ -n "$(ls bifrost-http/ui 2>/dev/null)" ] || { mkdir -p bifrost-http/ui; echo '<html>Bifrost UI not built</html>' > bifrost-http/ui/index.html; }
go build -trimpath -ldflags="-w -s" -o "$OUT/bifrost-http" ./bifrost-http
mkdir -p chimera-plugin && cp "$HERE/chimera-plugin/main.go" chimera-plugin/main.go
go build -trimpath -buildmode=plugin -o "$OUT/chimera.so" ./chimera-plugin
echo "Built $OUT/bifrost-http and $OUT/chimera.so"
