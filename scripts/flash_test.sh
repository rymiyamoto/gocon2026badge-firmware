#!/bin/sh
# Usage: flash_test.sh
#
# flash.sh を偽の picotool・tinygo・stty・sleep で動かし、書き込みの有無と終了コードを確かめる
set -eu

flash=$(cd "$(dirname "$0")" && pwd)/flash.sh
sh=$(command -v sh)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/nopicotool"
echo uf2 >"$work/fw.uf2"
: >"$work/empty.uf2"

# PATH をここだけにして、つながっている実機に本物のコマンドが届かないようにする
for cmd in awk cat grep paste tr; do
	ln -s "$(command -v "$cmd")" "$work/bin/$cmd"
done

cat >"$work/bin/picotool" <<'EOF'
echo "picotool $*" >>"$WORK/log"
if [ "$1" = load ]; then exit "$LOAD"; fi
# 切り替えたあとは AFTER を 1 回に 1 つずつ返し、最後の値を続ける
if [ -e "$WORK/switched" ]; then
	set -- $AFTER
	n=$(cat "$WORK/switched")
	echo $((n + 1)) >"$WORK/switched"
	while [ "$n" -gt 0 ] && [ $# -gt 1 ]; do
		shift
		n=$((n - 1))
	done
	state=$1
else
	state=$BEFORE
fi
case $state in
0) printf 'No accessible RP-series devices in BOOTSEL mode were\nfound.\n'; exit 249 ;;
1) echo 'Program Information' ;;
many) echo 'Multiple RP-series devices in BOOTSEL mode found:' ;;
denied)
	printf 'No accessible RP-series devices in BOOTSEL mode were found.\n'
	printf 'Device at bus 1, address 2 appears to be in BOOTSEL mode, but picotool was unable\nto connect.\n'
	exit 249
	;;
*) echo 'ERROR: libusb'; exit 1 ;;
esac
EOF
cat >"$work/bin/tinygo" <<'EOF'
echo "Port                 ID        Boards"
# VID の照合が ID の先頭に固定されていないと誤って一致する ID
echo "/dev/other1          1234:2E8A"
echo "/dev/other2          12E8A:0001"
case $PORTS in
fail) exit 1 ;;
0) ;;
1) echo "/dev/a               2E8A:0003 waveshare-rp2040-zero" ;;
2) printf '/dev/a 2E8A:0003 waveshare-rp2040-zero\n/dev/b 2E8A:000A pico\n' ;;
esac
EOF
cat >"$work/bin/stty" <<'EOF'
# STTY は受け付けるオプション（GNU は -F、BSD は -f）
[ "$1" = "$STTY" ] || exit 1
echo "stty $2 $3" >>"$WORK/log"
echo 0 >"$WORK/switched"
EOF
echo : >"$work/bin/sleep"
for cmd in picotool tinygo stty sleep; do
	{
		echo "#!$sh"
		cat "$work/bin/$cmd"
	} >"$work/tmp"
	mv "$work/tmp" "$work/bin/$cmd"
	chmod +x "$work/bin/$cmd"
done
for cmd in "$work"/bin/*; do
	[ "${cmd##*/}" = picotool ] || ln -s "$cmd" "$work/nopicotool/"
done

failed=0
# 指定の - は引数なし、empty は空の引数。切替と書込の - は、実行されないこと。
# 文言は出力の末尾と照合し、空なら何も出ないことを確かめる。別の理由で止まったのに通るのと、余計な案内が付くのを防ぐ。
# uf2 は省くと fw.uf2
while IFS='|' read -r name arg PORTS BEFORE AFTER STTY LOAD want_exit want_stty want_load want_msg uf2; do
	case $name in '' | '#'*) continue ;; esac
	rm -f "$work/switched"
	: >"$work/log"
	uf2=$work/${uf2:-fw.uf2}
	set -- "$uf2"
	case $arg in
	-) ;;
	empty) set -- "$@" '' ;;
	*) set -- "$@" "$arg" ;;
	esac
	bin=$work/bin
	[ "$BEFORE" != missing ] || bin=$work/nopicotool
	got=0
	env -i PATH="$bin" WORK="$work" PORTS="$PORTS" BEFORE="$BEFORE" AFTER="$AFTER" STTY="$STTY" LOAD="$LOAD" \
		"$sh" "$flash" "$@" >"$work/out" 2>&1 </dev/null || got=$?
	want=$(
		[ "$want_stty" = - ] || echo "stty $want_stty 1200"
		[ "$want_load" = - ] || echo "picotool load -v -x $uf2"
	)
	if [ "$got" = "$want_exit" ] && [ "$(grep -v '^picotool info$' "$work/log" || :)" = "$want" ] &&
		case $(cat "$work/out") in
		'') [ -z "$want_msg" ] ;;
		*"$want_msg") [ -n "$want_msg" ] ;;
		*) false ;;
		esac; then
		echo "ok   $name"
	else
		failed=1
		echo "FAIL ${name}（終了コード ${got}、期待は ${want_exit}、文言は「${want_msg}」）"
		cat "$work/log" "$work/out"
	fi
done <<'EOF'
# 名前|指定|ポート|BOOTSEL|切替後の BOOTSEL|stty|load|終了コード|切替|書込|文言|uf2
ポート 0・BOOTSEL 0|-|0|0|0|-f|0|1|-|-|BOOTSEL の基板が見つかりません。バッジを外し、BOOTSEL を押しながらつなぎ直して、もう一度実行してください。
ポート 0・BOOTSEL 1|-|0|1|1|-f|0|0|-|load|
ポート 0・BOOTSEL 複数|-|0|many|many|-f|0|1|-|-|BOOTSEL の基板が複数あります。バッジ以外を外して、もう一度実行してください。
ポート 0・数えられない|-|0|error|error|-f|0|1|-|-|picotool info が失敗し（終了コード 1）、BOOTSEL の基板を数えられません。書き込みは中止しました。
ポート 0・開けない機器|-|0|denied|denied|-f|0|1|-|-|picotool info が失敗し（終了コード 249）、BOOTSEL の基板を数えられません。書き込みは中止しました。
ポート 1・BOOTSEL 0（BSD）|-|1|0|1|-f|0|0|/dev/a|load|
ポート 1・BOOTSEL 0（GNU）|-|1|0|1|-F|0|0|/dev/a|load|
ポート 1・BOOTSEL 1|-|1|1|1|-f|0|1|-|-|/dev/a のほかに BOOTSEL の基板があり、書き込み先を決められません。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
ポート 1・BOOTSEL 複数|-|1|many|many|-f|0|1|-|-|/dev/a のほかに BOOTSEL の基板があり、書き込み先を決められません。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
ポート 1・数えられない|-|1|error|1|-f|0|1|-|-|picotool info が失敗し（終了コード 1）、BOOTSEL の基板を数えられません。書き込みは中止しました。
ポート 1・開けない機器|-|1|denied|1|-f|0|1|-|-|picotool info が失敗し（終了コード 249）、BOOTSEL の基板を数えられません。書き込みは中止しました。
ポート複数・BOOTSEL 0|-|2|0|1|-f|0|1|-|-|PORT=<ポート> で指定してください: /dev/a /dev/b
ポート複数・BOOTSEL 1|-|2|1|1|-f|0|1|-|-|PORT=<ポート> で指定してください: /dev/a /dev/b
ポート複数・BOOTSEL 複数|-|2|many|many|-f|0|1|-|-|PORT=<ポート> で指定してください: /dev/a /dev/b
ポート複数・数えられない|-|2|error|1|-f|0|1|-|-|PORT=<ポート> で指定してください: /dev/a /dev/b
遅れて切り替わる|-|1|0|0 denied 0 1|-f|0|0|/dev/a|load|
20 回目で切り替わる|-|1|0|0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1|-f|0|0|/dev/a|load|
21 回目では遅い|-|1|0|0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1|-f|0|1|/dev/a|-|BOOTSEL の基板が見つかりません。バッジを外し、BOOTSEL を押しながらつなぎ直して、もう一度実行してください。
切り替わらない|-|1|0|0|-f|0|1|/dev/a|-|BOOTSEL の基板が見つかりません。バッジを外し、BOOTSEL を押しながらつなぎ直して、もう一度実行してください。
切り替え後に複数|-|1|0|0 many 1|-f|0|1|/dev/a|-|BOOTSEL の基板が複数あります。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
切り替え後に数えられない|-|1|0|denied|-f|0|1|/dev/a|-|picotool info が失敗し（終了コード 249）、BOOTSEL の基板を数えられません。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
uf2 なし・ポート 0|-|0|1|1|-f|0|1|-|-|missing.uf2 がないか、空です。ビルドし直してください。|missing.uf2
uf2 なし・ポート 1|-|1|0|1|-f|0|1|-|-|missing.uf2 がないか、空です。ビルドし直してください。|missing.uf2
uf2 が空・ポート 0|-|0|1|1|-f|0|1|-|-|empty.uf2 がないか、空です。ビルドし直してください。|empty.uf2
uf2 が空・ポート 1|-|1|0|1|-f|0|1|-|-|empty.uf2 がないか、空です。ビルドし直してください。|empty.uf2
picotool なし・ポート 0|-|0|missing|1|-f|0|1|-|-|picotool が見つかりません。mise install で入れて、mise x -- make flash で実行してください。
picotool なし・ポート 1|-|1|missing|1|-f|0|1|-|-|picotool が見つかりません。mise install で入れて、mise x -- make flash で実行してください。
tinygo ports の失敗|-|fail|1|1|-f|0|1|-|-|tinygo ports が失敗し、ポートを調べられません。PORT=<ポート> で指定してください。
stty の失敗|-|1|0|1|none|0|1|-|-|/dev/a を 1200 baud で開けません。バッジを外し、BOOTSEL を押しながらつなぎ直して、もう一度実行してください。
指定・ポート複数|/dev/b|2|0|1|-f|0|0|/dev/b|load|
指定・tinygo ports の失敗|/dev/b|fail|0|1|-f|0|0|/dev/b|load|
指定・BOOTSEL 1|/dev/b|1|1|1|-f|0|1|-|-|/dev/b のほかに BOOTSEL の基板があり、書き込み先を決められません。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
指定・切り替わらない|/dev/b|2|0|0|-f|0|1|/dev/b|-|BOOTSEL の基板が見つかりません。BOOTSEL を押しながらバッジをつなぎ直してください。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
指定・stty の失敗|/dev/b|2|0|1|none|0|1|-|-|/dev/b を 1200 baud で開けません。BOOTSEL を押しながらバッジをつなぎ直してください。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
指定・切り替え後に複数|/dev/b|2|0|many|-f|0|1|/dev/b|-|BOOTSEL の基板が複数あります。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
指定・切り替え後に数えられない|/dev/b|2|0|denied|-f|0|1|/dev/b|-|picotool info が失敗し（終了コード 249）、BOOTSEL の基板を数えられません。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
指定・load の失敗|/dev/b|2|0|1|-f|3|3|/dev/b|load|書き込みに失敗しました。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
空の指定・BOOTSEL 1|empty|0|1|1|-f|0|1|-|-|PORT が空です。PORT=<ポート> で指定するか、指定せずに実行してください。
load の失敗・ポート 0|-|0|1|1|-f|3|3|-|load|
load の失敗・ポート 1|-|1|0|1|-f|3|3|/dev/a|load|書き込みに失敗しました。バッジが BOOTSEL のまま残っていることがあります。バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。
EOF
exit "$failed"
