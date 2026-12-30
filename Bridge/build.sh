#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Dist
"${ESBUILD:-esbuild}" Bridge/main.cjs --platform=node --target=node22 --bundle --format=cjs --minify --outfile=Dist/suno.cjs --metafile=Dist/metadata.json
python3 Bridge/notices.py
