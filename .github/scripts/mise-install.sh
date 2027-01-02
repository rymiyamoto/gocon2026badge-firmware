#!/bin/sh
# Usage: mise-install.sh <ツール>...
#
# CI で mise 本体を入れ、渡したツールを mise.lock のバージョンと sha256 のとおりに入れて PATH に通す。
# linux-x64 専用で、リポジトリの最上位で実行する
set -eu

# Renovate がこの 2 行をまとめて上げる（renovate.json の customManagers）。sha256 は linux-x64.tar.gz のもの
version=v2026.12.14
sha256=96d3df4db1da424866732d9b0c1b7341b9ecc7b8e683268b301369e7bd8321a3

# 引数なしの mise install は mise.toml のすべてを入れる
[ $# -gt 0 ] || {
	echo "使い方: mise-install.sh <ツール>..." >&2
	exit 2
}

archive=$RUNNER_TEMP/mise.tar.gz
curl -fsSL --retry 3 -o "$archive" \
	"https://github.com/jdx/mise/releases/download/$version/mise-$version-linux-x64.tar.gz"
echo "$sha256  $archive" | sha256sum -c -
tar -xzf "$archive" -C "$RUNNER_TEMP"
mise=$RUNNER_TEMP/mise/bin/mise

"$mise" install "$@"
for tool in "$@"; do
	# bin-paths は入っていないツールを黙って飛ばして 0 で終わり、返したパスの中身も確かめない。
	# そのままだと runner に元からあるバージョンで進む。渡すツールは実行ファイルも同じ名前のものに限る
	paths=$("$mise" bin-paths "$tool")
	found=
	while IFS= read -r dir; do
		if [ -f "$dir/$tool" ] && [ -x "$dir/$tool" ]; then found=1; fi
	done <<-EOF
		$paths
	EOF
	[ -n "$found" ] || {
		echo "$tool の実行ファイルが mise の入れた先にない: ${paths:-パスが空}" >&2
		exit 1
	}
	printf '%s\n' "$paths" >>"$GITHUB_PATH"
done
