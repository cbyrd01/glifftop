# Short names for the commands in scripts/. `make` alone lists them.
.PHONY: help build run test kit ios release cask setup clean

# The repository, for clean's paths wherever make is run from.
root := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))

help: ## list these targets
	@awk -F ':.*## ' '/^[a-z]+:.*## / { printf "  make %-6s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

build: ## build the app (Debug) into .build/xcode
	scripts/app-build.sh

# open only brings a running Glifftop forward, so the new build would not start.
run: ## build the app, then open it (quit Glifftop first)
	@if pgrep -xq -U "$$(id -u)" Glifftop; then echo "make run: quit Glifftop first" >&2; exit 1; fi
	scripts/app-build.sh
	open .build/xcode/Build/Products/Debug/Glifftop.app

# The gate's tools are mise's, even before the shell has put them on PATH. Only `mise install`
# installs them: mise exec would install a missing one without asking.
test: ## the full gate, as before every commit
	MISE_EXEC_AUTO_INSTALL=false mise exec -- scripts/test.sh

kit: ## GliffKit's tests alone; FILTER=CBORTests runs one suite
	swift test --package-path Packages/GliffKit $(if $(FILTER),--filter '$(FILTER)')

ios: ## check that GliffKit compiles for iOS
	scripts/ios-check.sh

# The gate inside it needs mise's tools, as test does.
release: ## a signed, notarized DMG to try (TAG=v0.1.0-alpha.1: the gate, then a draft release)
	MISE_EXEC_AUTO_INSTALL=false mise exec -- scripts/release.sh $(or $(TAG),--local)

cask: ## after publishing TAG=v…: a pull request moving the Homebrew tap's cask to it
	scripts/update-cask.sh $(TAG)

setup: ## once per clone: the gate's tools, the git hooks, the crates and Apple's skills
	mise install
	scripts/install-hooks.sh
	MISE_EXEC_AUTO_INSTALL=false mise exec -- scripts/cargo-net.sh fetch --locked
	scripts/check-apple-skills.sh --install

# Not all of .build: a changed Apple skills export is kept there for review.
clean: ## delete the build output
	cd '$(root)' && rm -rf .build/xcode .build/ios-check .build/ios-check-spm Packages/GliffKit/.build \
	    tools/encode-fixtures/.build tools/fake-server/target
