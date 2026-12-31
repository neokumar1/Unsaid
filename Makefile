.PHONY: app try test samples recall icon release install clean

app: ## Build build/Unsaid.app
	@scripts/bundle.sh

try: samples ## Open a separate copy with a made-up letter
	@TRY=1 scripts/bundle.sh
	@open -n -a "$(CURDIR)/build/Unsaid Try.app" build/samples/Letter.pdf

test: ## Build and run every test
	@scripts/test.sh

samples: ## Write made-up documents to build/samples
	@scripts/swift.sh run -c release UnsaidRender samples build/samples

recall: ## Count the words the text reader misses on made-up pages
	@scripts/swift.sh run -c release UnsaidRender recall build

icon: ## Make the app icon again after changing it. All its looks take Xcode, see scripts/icon.sh
	@scripts/swift.sh run -c release UnsaidRender icon build/Unsaid.iconset
	@iconutil -c icns build/Unsaid.iconset -o Support/Unsaid.icns
	@scripts/icon.sh

release: ## Make build/release/Unsaid.dmg
	@scripts/release.sh

install: app ## Copy Unsaid to the Applications folder and open it
	@scripts/install.sh

clean:
	@rm -rf .build build
