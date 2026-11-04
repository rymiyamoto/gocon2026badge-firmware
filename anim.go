package main

import (
	_ "embed"

	"tinygo.org/x/drivers/st7789"
)

// D ボタンで入るアニメーション画面。tools/video2anim.py が作る
// 16 色パレット + 差分 RLE の動画を 2 倍に拡大して中央に表示し、ループ再生する。

//go:embed images/anim.bin
var animData string

const (
	animHeaderLen = 4 + 16*2 // フレーム数(2) 幅(1) 高さ(1) パレット(16 x RGB565)
	animTicks     = 3        // 表示更新 (30Hz) 何回ごとにフレームを進めるか (= 10fps)
)

var (
	animW, animH int
	animFrames   int
	animFrame    int
	animOff      int
	animTick     int
	animIdx      [96 * 120]uint8 // 現在フレームの色番号 (差分展開の基準)
	animPal      [16][2]byte
)

// animDecode は次のフレームを animIdx へ展開する。
func animDecode() {
	n := int(animData[animOff]) | int(animData[animOff+1])<<8
	animOff += 2
	t := animData[animOff : animOff+n]
	animOff += n

	total := animW * animH
	p := 0
	for k := 0; k < len(t) && p < total; {
		b := t[k]
		if b < 0x80 {
			p += int(b) + 1
			k++
			continue
		}
		c := b & 0x0F
		run := int(t[k+1]) + 1
		k += 2
		for ; run > 0 && p < total; run-- {
			animIdx[p] = c
			p++
		}
	}
}

// animRender は animIdx を 2 倍に拡大して pixelBuf の中央へ描く。
func animRender() {
	raw := pixelBuf.RawBuffer()
	x0 := (240 - animW*2) / 2
	y0 := (240 - animH*2) / 2
	for y := 0; y < animH; y++ {
		for x := 0; x < animW; x++ {
			c := animPal[animIdx[y*animW+x]]
			o := ((y0+y*2)*240 + x0 + x*2) * 2
			raw[o], raw[o+1] = c[0], c[1]
			raw[o+2], raw[o+3] = c[0], c[1]
			raw[o+480], raw[o+481] = c[0], c[1]
			raw[o+482], raw[o+483] = c[0], c[1]
		}
	}
}

func animInit(display st7789.Device) error {
	spiBus.Wait()

	animFrames = int(animData[0]) | int(animData[1])<<8
	animW = int(animData[2])
	animH = int(animData[3])
	for i := range animPal {
		animPal[i][0] = animData[4+i*2]
		animPal[i][1] = animData[5+i*2]
	}
	animFrame = 0
	animTick = 0
	animOff = animHeaderLen
	animDecode()

	// 余白 (拡大後の動画の外側) は先頭画素 (背景色) で塗る
	bg := animPal[animIdx[0]]
	raw := pixelBuf.RawBuffer()
	for i := 0; i < len(raw); i += 2 {
		raw[i], raw[i+1] = bg[0], bg[1]
	}
	animRender()
	return display.DrawBitmap(0, 0, pixelBuf)
}

func updateAnim(display st7789.Device) error {
	animTick++
	if animTick%animTicks != 0 {
		return nil
	}

	// 前の DMA 転送が pixelBuf を読んでいる間は書き換えない
	spiBus.Wait()

	animFrame++
	if animFrame >= animFrames {
		// 先頭はキーフレームなので、巻き戻すだけでループできる
		animFrame = 0
		animOff = animHeaderLen
	}
	animDecode()
	animRender()
	return display.DrawBitmap(0, 0, pixelBuf)
}
