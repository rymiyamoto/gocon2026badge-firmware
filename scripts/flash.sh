#!/bin/sh
# Usage: flash.sh <uf2> [<シリアルポート>]
#
# https://github.com/tamachi-go/kandogo の scripts/flash.sh と scripts/port.sh を縮めたもの
# Copyright (c) 2026 tamachi.go
# SPDX-License-Identifier: MIT
# 許諾文は LICENSE.txt にあるものと同じ
#
# USB の ID は RP2040 の基板どうしで見分けられないので、書き込み先を 1 台に決められないときは中止する
set -eu

uf2=$1
bootsel_hint="バッジを外し、BOOTSEL を押しながらつなぎ直して、もう一度実行してください。"
only_badge="バッジ以外の Raspberry Pi 系の基板を外し、PORT を付けずにもう一度実行してください。"
# バッジを切り替えたあとだけ入れる
switched_hint=

die() {
	echo "$1" >&2
	exit 1
}

# 切り替えたあとで load が失敗すると、バッジが BOOTSEL のまま残る
[ -s "$uf2" ] || die "$uf2 がないか、空です。ビルドし直してください。"

# 下の bootsel_count で失敗すると、ほかの原因と見分けにくい
command -v picotool >/dev/null 2>&1 ||
	die "picotool が見つかりません。mise install で入れて、mise x -- make flash で実行してください。"

# BOOTSEL の機器の数を count に 0 / 1 / many / error で入れる。
# picotool info は複数台でも成功し、0 台でも開けない機器があるときも同じ 249（-7）で終わるので、文言で分ける。
# 出力は 80 桁で折り返されるので、1 行にしてから探す
bootsel_count() {
	status=0
	out=$(picotool info 2>&1) || status=$?
	count=error
	case $status:$(printf '%s\n' "$out" | tr -s '\n ' ' ') in
	0:*"Multiple RP-series devices"*) count=many ;;
	0:*) count=1 ;;
	249:*"but picotool was unable to connect"*) ;;
	249:*"No accessible RP-series devices in BOOTSEL mode were found"*) count=0 ;;
	esac
}

if [ $# -ge 2 ]; then
	port=$2
	# ポートなしとして続けると、BOOTSEL の別の基板に書き込みうる
	[ -n "$port" ] || die "PORT が空です。PORT=<ポート> で指定するか、指定せずに実行してください。"
	# つなぎ直したバッジにはシリアルポートがない
	bootsel_hint="BOOTSEL を押しながらバッジをつなぎ直してください。$only_badge"
else
	# パイプでつなぐと tinygo ports の失敗が「ポートなし」に化ける
	list=$(tinygo ports) || die "tinygo ports が失敗し、ポートを調べられません。PORT=<ポート> で指定してください。"
	# 2E8A は Raspberry Pi の USB VID
	port=$(printf '%s\n' "$list" | awk '$2 ~ /^2E8A:/ { print $1 }')
	if [ "$(printf '%s\n' "$port" | grep -c .)" -gt 1 ]; then
		die "Raspberry Pi 系の基板が複数つながっています。バッジのポートを PORT=<ポート> で指定してください: $(printf '%s\n' "$port" | paste -sd ' ' -)"
	fi
fi

bootsel_count
if [ -n "$port" ] && [ "$count" != error ]; then
	[ "$count" = 0 ] ||
		die "$port のほかに BOOTSEL の基板があり、書き込み先を決められません。$only_badge"
	# TinyGo のファームは 1200 baud で開かれると BOOTSEL に切り替わる。-F は GNU、-f は BSD の stty
	stty -F "$port" 1200 2>/dev/null || stty -f "$port" 1200 2>/dev/null ||
		die "$port を 1200 baud で開けません。$bootsel_hint"
	switched_hint="バッジが BOOTSEL のまま残っていることがあります。$only_badge"
	# 切り替わる途中は数えられないことがあるので、error でも待つ
	tries=20
	while [ "$tries" -gt 0 ]; do
		bootsel_count
		case $count in 1 | many) break ;; esac
		sleep 0.25
		tries=$((tries - 1))
	done
fi

case $count in
1) ;;
0) die "BOOTSEL の基板が見つかりません。$bootsel_hint" ;;
many) die "BOOTSEL の基板が複数あります。${switched_hint:-バッジ以外を外して、もう一度実行してください。}" ;;
*)
	printf '%s\n' "$out" >&2
	die "picotool info が失敗し（終了コード ${status}）、BOOTSEL の基板を数えられません。${switched_hint:-書き込みは中止しました。}"
	;;
esac

# このあとに別の基板が BOOTSEL で現れても、picotool は複数台への書き込みを断る
picotool load -v -x "$uf2" || {
	status=$?
	[ -z "$switched_hint" ] || echo "書き込みに失敗しました。$switched_hint" >&2
	exit "$status"
}
