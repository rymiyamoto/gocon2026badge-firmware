#!/bin/sh
# CI で mise 本体を入れ、mise.toml のツールを mise.lock のバージョンと sha256 のとおりに入れて PATH に通す。
# linux-x64 専用で、リポジトリの最上位で実行する
set -eu

# Renovate がこの 2 行をまとめて上げる（renovate.json の customManagers）。sha256 は linux-x64.tar.gz のもの
version=v2026.12.14
sha256=96d3df4db1da424866732d9b0c1b7341b9ecc7b8e683268b301369e7bd8321a3

archive=$RUNNER_TEMP/mise.tar.gz
curl -fsSL --retry 3 -o "$archive" \
	"https://github.com/jdx/mise/releases/download/$version/mise-$version-linux-x64.tar.gz"
echo "$sha256  $archive" | sha256sum -c -
tar -xzf "$archive" -C "$RUNNER_TEMP"
mise=$RUNNER_TEMP/mise/bin/mise

"$mise" install
"$mise" bin-paths >>"$GITHUB_PATH"
