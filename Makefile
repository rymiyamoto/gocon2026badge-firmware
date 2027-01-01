.PHONY: build flash nametag image lint fmt fmt-check

# machine などは普通の Go ではコンパイルできないので、golangci-lint にはこのドライバーで型情報を渡す
# タグが無いモジュールなので擬似バージョンで指す
DRIVER_VERSION := v0.0.0-20270101041303-400a2d5554af
DRIVER         := out/tools/tinygo-packages-driver

# 値の ' と $ を、シェルと make に解釈させずに渡す
shquote = '$(subst ','\'',$(value $(1)))'

build:
	mkdir -p out
	tinygo build -o ./out/gocon2026badge.uf2 --target ./waveshare-rp2040-zero-2m.json --size short --stack-size 8kb .

# 環境変数の PORT は Web の開発環境などで別の意味に使われるので、コマンドラインのときだけ渡す
flash: build
	./scripts/flash.sh ./out/gocon2026badge.uf2 $(if $(filter command line,$(origin PORT)),$(call shquote,PORT))

nametag:
	./gen-nametag.sh $(call shquote,NAME) $(call shquote,X) $(call shquote,GITHUB)

image:
	go run ./cmd/png2rgb565 -in $(call shquote,IN) -out $(call shquote,OUT)

lint: $(DRIVER)
	GOPACKAGESDRIVER='$(CURDIR)/$(DRIVER)' TINYGO_TARGET=./waveshare-rp2040-zero-2m.json \
		TINYGO_PACKAGES_DRIVER_CACHE='$(CURDIR)/out/cache/tinygo-packages-driver' golangci-lint run .
	golangci-lint run ./cmd/...

fmt:
	golangci-lint fmt

fmt-check:
	golangci-lint fmt --diff

# 型情報の形式は Go の版に依存するので、mise.toml・mise.lock で版が変わったら作り直す
$(DRIVER): Makefile mise.toml mise.lock
	GOBIN='$(CURDIR)/out/tools' go install github.com/tamachi-go/kandogo/tools/tinygo-packages-driver@$(DRIVER_VERSION)
