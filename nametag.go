package main

import (
	_ "embed"

	"tinygo.org/x/drivers/st7789"
)

// 名札画面と QR コード画面。画像は PC 側でレンダリングした RGB565(BE) raw を
// 焼き込む。

//go:embed images/nametag.rgb565
var nametagImg string

//go:embed images/qrcode.rgb565
var qrcodeImg string

//go:embed images/tamachi.rgb565
var tamachiImg string

//go:embed images/tamachi_qrcode.rgb565
var tamachiQRCodeImg string

//go:embed images/techkadan.rgb565
var techkadanImg string

//go:embed images/techkadan_qrcode.rgb565
var techkadanQRCodeImg string

// drawFullImage は 240x240 の RGB565 raw を全画面に表示する
func drawFullImage(display st7789.Device, img string) error {
	// 前の DMA 転送が pixelBuf を読んでいる間は書き換えない
	spiBus.Wait()

	copy(pixelBuf.RawBuffer(), img)
	return display.DrawBitmap(0, 0, pixelBuf)
}
