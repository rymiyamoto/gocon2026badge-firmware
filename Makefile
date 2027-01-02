.PHONY: build flash nametag image lint fmt fmt-check

# machine などは普通の Go ではコンパイルできないので、golangci-lint にはこのドライバーで型情報を渡す
DRIVER_MOD := tools/tinygo-packages-driver
DRIVER     := out/tools/tinygo-packages-driver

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

# cmd のほかは、足したパッケージが漏れないよう .go のあるディレクトリをすべて TinyGo 向けとして見る。
# ./... は、ドライバーが out に書き出す .go まで対象にするので使えない
lint: $(DRIVER)
	@files=$$(git -c core.quotePath=false ls-files -co --exclude-per-directory=.gitignore -- '*.go' ':!cmd/') && \
	[ -n "$$files" ] && \
	dirs=$$(printf '%s\n' "$$files" | awk '{ sub("/?[^/]*$$", ""); if (!seen[$$0]++) print "./" $$0 }') || \
	{ echo '検査する .go の一覧が取れないか、1 つもない' >&2; exit 1; }; \
	set -x; GOPACKAGESDRIVER='$(CURDIR)/$(DRIVER)' TINYGO_TARGET=./waveshare-rp2040-zero-2m.json \
		TINYGO_PACKAGES_DRIVER_CACHE='$(CURDIR)/out/cache/tinygo-packages-driver' golangci-lint run $$dirs
	golangci-lint run ./cmd/...

fmt:
	golangci-lint fmt

fmt-check:
	golangci-lint fmt --diff

# 古い Go で作ったドライバーは、新しい Go の標準ライブラリを構文解析できないことがある。
# Go のバージョンは mise.toml と mise.lock で決まるので、変わったら作り直す
$(DRIVER): $(DRIVER_MOD)/go.mod $(DRIVER_MOD)/go.sum mise.toml mise.lock
	GOBIN='$(CURDIR)/$(@D)' go -C $(DRIVER_MOD) install github.com/tamachi-go/tinygo-packages-driver

.PHONY: actionlint zizmor shellcheck sh-fmt-check

# 検査を弱められる環境変数は引き継がない
unexport SHELLCHECK_OPTS ZIZMOR_CONFIG

# $(1) のコマンドに .sh をすべて渡す。$(2) は足す pathspec。
# git add の前のファイルも見る。個人の git の ignore で結果が変わらないよう、.gitignore だけを効かせる。
# 空白を含む名前を割らないよう、改行だけで区切る
define lint_sh
@files=$$(git -c core.quotePath=false ls-files -co --exclude-per-directory=.gitignore -- '*.sh' $(2)) && \
[ -n "$$files" ] || { echo '検査する .sh の一覧が取れないか、1 つもない' >&2; exit 1; }; \
IFS=$$(printf '\n_'); IFS=$${IFS%_}; \
set -fx; $(1) -- $$files
endef

# actionlint は shellcheck が見つからないと、黙って run: の中を見ない。
# pyflakes は mise で入れていないので、手元にあっても使わせない
actionlint:
	@command -v shellcheck >/dev/null || { echo 'shellcheck が見つからない' >&2; exit 1; }
	actionlint -pyflakes=

# --offline が無いと、環境変数にトークンがあるときだけ GitHub に問い合わせ、手元と CI で結果が変わる。
# --collect=all が無いと、個人の git の ignore に当たる workflow を黙って飛ばす
zizmor:
	zizmor --offline --no-progress --strict-collection --collect=all --no-config .github

# gen-nametag.sh は zsh で、shellcheck が対応していない（SC1071）。
# ホームの .shellcheckrc で結果が変わらないよう --norc を付ける
shellcheck:
	$(call lint_sh,shellcheck --norc,':!gen-nametag.sh')

# -i を渡すと、上の階層の .editorconfig を読まない。0 はタブ
sh-fmt-check:
	$(call lint_sh,shfmt -i 0 -d)
