# Short names for the commands in scripts/. `make` alone lists them.
.PHONY: help build run test kit ios setup clean

help: ## list these targets
	@awk -F ':.*## ' '/^[a-z]+:.*## / { printf "  make %-6s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

build: ## build the app (Debug) into .build/xcode
	scripts/app-build.sh

run: build ## build the app, then open it
	open .build/xcode/Build/Products/Debug/Glifftop.app

test: ## the full gate, as before every commit
	scripts/test.sh

kit: ## GliffKit's tests alone; FILTER=CBORTests runs one suite
	swift test --package-path Packages/GliffKit $(if $(FILTER),--filter '$(FILTER)')

ios: ## check that GliffKit compiles for iOS
	scripts/ios-check.sh

setup: ## once per clone: the gate's tools, the git hooks, the crates and Apple's skills
	mise install
	scripts/install-hooks.sh
	scripts/cargo-net.sh fetch --locked
	scripts/check-apple-skills.sh --install

# Not all of .build: a changed Apple skills export is kept there for review.
clean: ## delete the build output
	rm -rf .build/xcode .build/ios-check .build/ios-check-spm Packages/GliffKit/.build \
	    tools/encode-fixtures/.build tools/fake-server/target
