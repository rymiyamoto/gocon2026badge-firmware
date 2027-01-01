TINYGO_FLAGS := --target ./waveshare-rp2040-zero-2m.json --size short --stack-size 8kb

.PHONY: build flash nametag image

# 値の ' と $ を、シェルと make に解釈させずに渡す
shquote = '$(subst ','\'',$(value $(1)))'

build:
	mkdir -p out
	tinygo build -o ./out/gocon2026badge.uf2 $(TINYGO_FLAGS) .

flash:
	tinygo flash $(TINYGO_FLAGS) .

nametag:
	./gen-nametag.sh $(call shquote,NAME) $(call shquote,X) $(call shquote,GITHUB)

image:
	go run ./cmd/png2rgb565 -in $(call shquote,IN) -out $(call shquote,OUT)
