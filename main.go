package main

import (
	"image/color"
	"machine"
	"time"

	pio "github.com/tinygo-org/pio/rp2-pio"
	"github.com/tinygo-org/pio/rp2-pio/piolib"
	"tinygo.org/x/drivers/pixel"
	"tinygo.org/x/drivers/st7789"
	"tinygo.org/x/tinyfont"
	"tinygo.org/x/tinyfont/freesans"
)

func main() {
	err := run()
	for {
		println(err)
		time.Sleep(1 * time.Second)
	}
}

// 画面モード
type screenMode int

const (
	screenBadge screenMode = iota
	screenBreakout
	screenAnim
	screenNametag
	screenQR
	screenTamachi
	screenTamachiQR
	screenTechkadan
	screenTechkadanQR
	screenCyclone
)

func writeColors(ws *piolib.WS2812B, colors []uint32) {
	// LED の更新に失敗しても、画面とボタンは動かし続ける
	err := ws.WriteRaw(colors)
	if err != nil {
		println("write leds:", err.Error())
	}
}

const (
	white = 0x0F0F0FFF
	black = 0x000000FF
)

// 戻るのはエラーのときだけ
func run() error {
	err := machine.SPI1.Configure(machine.SPIConfig{
		Frequency: 64000000,
		Mode:      0,
		SCK:       machine.GPIO10,
		SDO:       machine.GPIO11,
		SDI:       machine.GPIO12, // 一旦ダミーで設定する
	})
	if err != nil {
		return err
	}

	// CS はラッパーが転送単位で制御する (非同期 DMA 転送中は Low を保持する必要が
	// あるため、ドライバには NoPin を渡す)
	spiBus = newDMASPI(machine.SPI1, machine.GPIO13)
	display := st7789.New(spiBus,
		machine.GPIO15, // RESET
		machine.GPIO14, // DC
		machine.NoPin,  // CS (GPIO13 は spiBus が管理)
		machine.GPIO12) // BL

	display.Configure(st7789.Config{
		Height: 240,
		Width:  240,
	})

	// Clear the screen to white
	display.FillScreen(color.RGBA{0x00, 0x00, 0x00, 0xFF})
	err = display.SetRotation(st7789.ROTATION_90)
	if err != nil {
		return err
	}

	tinyfont.WriteLine(&display, &freesans.Bold12pt7b, 00, 50, "Hello", color.RGBA{R: 255, G: 255, B: 0, A: 255})
	tinyfont.WriteLine(&display, &freesans.Bold12pt7b, 00, 80, "Gophers!", color.RGBA{R: 255, G: 0, B: 255, A: 255})

	err = drawImage(display)
	if err != nil {
		return err
	}

	btnA := machine.GPIO3
	btnB := machine.GPIO6
	btnR := machine.GPIO7
	btnU := machine.GPIO8
	btnL := machine.GPIO28
	btnD := machine.GPIO29

	buttons := []machine.Pin{btnA, btnB, btnR, btnU, btnL, btnD}
	for _, b := range buttons {
		b.Configure(machine.PinConfig{Mode: machine.PinInputPullup})
	}

	wsPin := machine.GPIO9
	// wsPin := machine.GPIO16
	s, err := pio.PIO0.ClaimStateMachine()
	if err != nil {
		return err
	}
	ws, err := piolib.NewWS2812B(s, wsPin)
	if err != nil {
		return err
	}
	err = ws.EnableDMA(true)
	if err != nil {
		return err
	}
	wsLeds := [16]uint32{}
	for i := range wsLeds {
		wsLeds[i] = black
	}
	writeColors(ws, wsLeds[:])

	initBadgeLEDs()

	// パネルの自走リフレッシュ (約 60Hz) に合わせた 1/60 秒ティック。
	// 偶数ティックで表示更新 (30Hz = パネルのちょうど 1/2)、奇数ティックで残りを回す
	ticker := time.Tick(time.Second / 60)
	cnt := 0
	screen := screenBadge
	var btnHeld [6]bool // 前回のポーリングで押されていたか

	// バッジ画面へ戻る
	toBadge := func() error {
		screen = screenBadge
		initBadgeLEDs() // 他モードの LED 演出で上書きされたパターンを復元
		// バッジ画面を全面復元
		return drawImage(display)
	}

	for {
		<-ticker

		if cnt%2 == 0 {
			var err error
			switch screen {
			case screenBreakout:
				err = updateBreakout(display)
			case screenAnim:
				err = updateAnim(display)
			case screenCyclone:
				err = updateCyclone(display)
			case screenBadge, screenNametag, screenQR, screenTamachi, screenTamachiQR, screenTechkadan, screenTechkadanQR:
				// 静止画なので、画面を切り替えたときにしか描かない
			}
			if err != nil {
				return err
			}
		} else {
			// LED 演出 (33ms 周期)。モードごとに切り替える
			switch screen {
			case screenBadge:
				rotate(true) // 2 色コメットの回転
			case screenBreakout:
				ledRainbow()
			case screenAnim:
				ledMatsuri()
			case screenNametag, screenQR, screenTamachi, screenTamachiQR, screenTechkadan, screenTechkadanQR:
				ledBreathe()
			case screenCyclone:
				ledCyclone()
			}
			writeColors(ws, ledBuffer[:])

			odd := cnt / 2
			if odd%2 != 0 {
				// ボタンの物理対応 (実機で確認済み):
				// 0=A, 1=B, 2=R, 3=U, 4=L, 5=D
				prevScreen := screen
				for i, b := range buttons {
					pressed := !b.Get()
					fire := pressed && !btnHeld[i]
					btnHeld[i] = pressed
					// 画面が変わったら、同時に押された残りのボタンを次の画面の操作にしない
					if !fire || screen != prevScreen {
						continue
					}

					switch screen {
					case screenBadge:
						switch i {
						case 0: // A: トップは名札固定のため何もしない
						case 1, 3: // U (B は現行ハードに無い): ブロック崩し画面へ
							screen = screenBreakout
							bkWipe = 0 // bkInit は幕の途中でも呼ばれるので、ここで戻す
							bkInit()
						case 5: // D: アニメーション画面へ
							screen = screenAnim
							err := animInit(display)
							if err != nil {
								return err
							}
						case 4: // L: 名札画面へ
							screen = screenNametag
							err := drawFullImage(display, nametagImg)
							if err != nil {
								return err
							}
						case 2: // R: サイクロンゲームへ
							screen = screenCyclone
							cycloneInit()
						}

					case screenBreakout:
						if i == 0 || i == 1 || i == 3 { // A/U: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenAnim:
						// どのボタンでもバッジ画面へ戻る
						err := toBadge()
						if err != nil {
							return err
						}

					case screenCyclone:
						// A はゲーム操作。U/L (と B) でバッジ画面へ
						if i == 1 || i == 3 || i == 4 {
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenNametag:
						switch i {
						case 5: // D: QR コード画面へ
							screen = screenQR
							err := drawFullImage(display, qrcodeImg)
							if err != nil {
								return err
							}
						case 0, 1, 4: // A/L: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenQR:
						switch i {
						case 3: // U: 名札画面へ戻る
							screen = screenNametag
							err := drawFullImage(display, nametagImg)
							if err != nil {
								return err
							}
						case 5: // D: tamachi.go 画面へ
							screen = screenTamachi
							err := drawFullImage(display, tamachiImg)
							if err != nil {
								return err
							}
						case 0, 1: // A: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenTamachi:
						switch i {
						case 3: // U: 自分の QR 画面へ戻る
							screen = screenQR
							err := drawFullImage(display, qrcodeImg)
							if err != nil {
								return err
							}
						case 5: // D: tamachi.go QR 画面へ
							screen = screenTamachiQR
							err := drawFullImage(display, tamachiQRCodeImg)
							if err != nil {
								return err
							}
						case 0, 1, 4: // A/L: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenTamachiQR:
						switch i {
						case 3: // U: tamachi.go 画面へ戻る
							screen = screenTamachi
							err := drawFullImage(display, tamachiImg)
							if err != nil {
								return err
							}
						case 5: // D: tech火団 画面へ
							screen = screenTechkadan
							err := drawFullImage(display, techkadanImg)
							if err != nil {
								return err
							}
						case 0, 1, 4: // A/L: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenTechkadan:
						switch i {
						case 3: // U: tamachi.go QR 画面へ戻る
							screen = screenTamachiQR
							err := drawFullImage(display, tamachiQRCodeImg)
							if err != nil {
								return err
							}
						case 5: // D: tech火団 QR 画面へ
							screen = screenTechkadanQR
							err := drawFullImage(display, techkadanQRCodeImg)
							if err != nil {
								return err
							}
						case 0, 1, 4: // A/L: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}

					case screenTechkadanQR:
						switch i {
						case 3: // U: tech火団 画面へ戻る
							screen = screenTechkadan
							err := drawFullImage(display, techkadanImg)
							if err != nil {
								return err
							}
						case 5: // D: 名札画面へ戻る
							screen = screenNametag
							err := drawFullImage(display, nametagImg)
							if err != nil {
								return err
							}
						case 0, 1, 4: // A/L: バッジ画面へ
							err := toBadge()
							if err != nil {
								return err
							}
						}
					}
				}
			}
		}

		cnt++
	}
}

func rotate(right bool) [NumLEDs]uint32 {
	if right {
		tmp := ledBuffer[0]
		for i := range ledBuffer[:] {
			ledBuffer[i] = ledBuffer[(i+1)%NumLEDs]
		}
		ledBuffer[NumLEDs-1] = tmp
	} else {
		tmp := ledBuffer[NumLEDs-1]
		for i := range ledBuffer[:] {
			ledBuffer[(i+1)%NumLEDs] = ledBuffer[i]
		}
		ledBuffer[0] = tmp
	}

	return ledBuffer
}

const (
	NumLEDs = 16
)

var ledBuffer [NumLEDs]uint32

// 0xGGRRBBAA の形にパックするヘルパー関数
func toGGRRBBAA(g, r, b, a uint8) uint32 {
	return (uint32(g) << 24) | (uint32(r) << 16) | (uint32(b) << 8) | uint32(a)
}

// 簡単なHSVからRGBへの変換関数（レインボー用）
// hue: 0-359, sat: 0-255, val: 0-255
func hsvToRGB(h int, s, v uint8) (r, g, b uint8) {
	if s == 0 {
		return v, v, v
	}

	f := float32(h%60) / 60.0
	p := uint8(float32(v) * (1.0 - float32(s)/255.0))
	q := uint8(float32(v) * (1.0 - f*float32(s)/255.0))
	t := uint8(float32(v) * (1.0 - (1.0-f)*float32(s)/255.0))

	switch h / 60 {
	case 0:
		return v, t, p
	case 1:
		return q, v, p
	case 2:
		return p, v, t
	case 3:
		return p, q, v
	case 4:
		return t, p, v
	default:
		return v, p, q
	}
}

var (
	pixelBuf = pixel.NewImage[pixel.RGB565BE](240, 240)
	spiBus   *dmaSPI
)

func initImage() error {
	raw := pixelBuf.RawBuffer()
	copy(raw, background565)
	return nil
}

func drawImage(display st7789.Device) error {
	// 前フレームの DMA 転送が終わる前に pixelBuf を書き換えたり
	// DC を切り替えたりしないよう、ここで完了を待つ
	spiBus.Wait()

	err := initImage()
	if err != nil {
		return err
	}

	// DrawBitmap 内の最後のフレーム転送は DMA にキックして即座に戻る
	return display.DrawBitmap(0, 0, pixelBuf)
}
