.PHONY: help build test run release clean

help:
	@printf '%s\n' \
		'make build    Build the app and helper' \
		'make test     Run the test suite' \
		'make run      Build and run the app' \
		'make release  Build signed packages (optional: VERSION=..., SIGN_IDENTITY=...)' \
		'make clean    Remove Swift build artifacts'

build:
	swift build

test:
	swift test

run:
	swift run MacPortsApp

release:
	@SIGN_IDENTITY="$${SIGN_IDENTITY:-auto}"; \
	if [ "$$SIGN_IDENTITY" = "-" ]; then \
		echo "make release requires a team-signed identity; use scripts/package.sh for ad-hoc builds." >&2; \
		exit 1; \
	fi; \
	export SIGN_IDENTITY; \
	./scripts/package.sh "$${VERSION}"

clean:
	swift package clean
