.PHONY: build nametag image

build:
	mkdir -p out
	tinygo build -o ./out/gocon2026badge.uf2 --target ./waveshare-rp2040-zero-2m.json --size short --stack-size 8kb .

nametag:
	./gen-nametag.sh '$(NAME)' '$(X)' '$(GITHUB)'

image:
	go run ./cmd/png2rgb565 -in '$(IN)' -out '$(OUT)'
