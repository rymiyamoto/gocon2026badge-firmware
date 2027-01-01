# gocon2026badge-firmware

Go Conference 2026 バッジ（RP2040、240x240 の ST7789 液晶、WS2812B の LED 16 個）のファームウェア。TinyGo で書いている。

[sago35/keyboards の gocon2026badge](https://github.com/sago35/keyboards/tree/main/gocon2026badge) からの派生で、ファームウェアの部分だけを履歴つきで切り出した。基板データとビルドガイドは元のリポジトリにある。

## ビルド

[mise](https://mise.jdx.dev/) で、ビルドを確かめている版の Go と [TinyGo](https://tinygo.org/)、書き込みに使う [picotool](https://github.com/raspberrypi/picotool)、検査に使う actionlint・zizmor・shellcheck・shfmt が入る。対応しているのは Apple Silicon の Mac と x64 の Linux。ほかの環境では、`mise.toml` にある版の Go・TinyGo・picotool を自分で入れ、このあとのコマンドは `mise x --` を外して実行する。

```sh
mise trust
mise install
mise x -- make build
```

`out/gocon2026badge.uf2` ができる。

Go のコードは `mise x -- make fmt` で整形し、`mise x -- make lint` で検査する（golangci-lint）。CI でも同じ検査を流す。

## 書き込み

バッジを PC につなぎ、ビルドして picotool で書き込む。

```sh
mise x -- make flash
```

このファームウェアが動いていれば、つないだまま自動で BOOTSEL に切り替わる。切り替わらないときは、BOOTSEL ボタンを押しながらつなぎ直して、もう一度実行する。

ほかの Raspberry Pi 系の基板（Pico など）は外しておく。複数あると中止し、別の基板だけがつながっているとそちらに書き込む。つないだままにするなら、`mise x -- tinygo ports` で調べたバッジのシリアルポートを指定する。

```sh
mise x -- make flash PORT=<シリアルポート>
```

`PORT` を付けても切り替わらないときは、ほかの基板を外し、BOOTSEL ボタンを押しながらバッジをつなぎ直して、`PORT` を付けずに実行する。

Linux では、libusb-1.0（Debian / Ubuntu なら `libusb-1.0-0` パッケージ）、picotool の udev ルール（[60-picotool.rules](https://github.com/raspberrypi/picotool/blob/master/udev/60-picotool.rules)）と、シリアルポートを開く権限（Debian / Ubuntu なら `dialout` グループ）が要る。Linux の実機では確かめていない。

手で書き込むなら、BOOTSEL で現れる `RPI-RP2` ドライブに `out/gocon2026badge.uf2` をコピーする。

## 画像の作り直し

作り直したら `mise x -- make build` でファームウェアに焼き込む。

### 名札

[ImageMagick](https://imagemagick.org/)（`magick` コマンド）と zsh が要る。

```sh
mise x -- make nametag NAME='名前' X='@x_id' GITHUB='github_id'
```

`nametag.png` と `images/nametag.rgb565` を上書きする。今入っている `nametag.png` はこのスクリプトで作ったものではない。フォントの既定は macOS のもので、`NAMETAG_FONT` と `NAMETAG_MONO_FONT` にフォントファイルのパスを渡すと変えられる。

自分で用意した 240x240 の PNG を使うなら、`nametag.png` に置いて変換する。

```sh
mise x -- make image IN=nametag.png OUT=images/nametag.rgb565
```

### そのほかの画像

240x240 の PNG を、ファームウェアに焼き込む形式に変換する。

```sh
mise x -- make image IN=qrcode.png OUT=images/qrcode.rgb565
```

### アニメーション

ffmpeg と Python の Pillow が要る。元の動画はこのリポジトリに入っていない。

```sh
python3 tools/video2anim.py INPUT.mp4 images/anim.bin
```

切り抜く範囲や背景色は元の動画に合わせた値が既定なので、別の動画では `--crop` や `--bg` を指定する。

## 検査

CI で見ている workflow とシェルスクリプトの検査を手元で流す。

```sh
mise x -- make actionlint zizmor shellcheck sh-fmt-check
```

## ライセンス

コードは MIT License（[LICENSE.txt](LICENSE.txt)）。画像とアニメーションは MIT の対象とは限らない。

Go の Gopher は [Renee French](http://reneefrench.blogspot.com) が作ったキャラクターで、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) で[公開されている](https://go.dev/brand)。次の素材は Gopher を描いたもの。

- `tamachi.png` と `images/tamachi.rgb565`
