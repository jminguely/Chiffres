.PHONY: install install-fast test branding dev clean release-check release release-dry

## Full routine: run tests, compile Release, install to /Applications/Chiffres.app, and launch
install:
	./scripts/install.sh

## Fast reinstall: skip tests, compile Release, install to /Applications/Chiffres.app, and launch
install-fast:
	./scripts/install.sh --skip-tests

## Run all ChiffresCore / ChiffresPDF / ChiffresMigration tests
test:
	cd Packages/ChiffresKit && swift test

## Regenerate AppIcon.appiconset, AppIconPreview, and BrandMark assets from vector script
branding:
	swift scripts/generate-branding.swift

## Regenerate Xcode project and open in Xcode
dev:
	xcodegen generate
	open Chiffres.xcodeproj

## Verify signing identity, notarization profile, Sparkle key and GitHub access for releases
release-check:
	./scripts/release-check.sh

## Publish a release: make release BUMP=patch|minor|major   (or VERSION=1.2.0)
##   optional: NOTES="..." | NOTES_FILE=path   YES=1 to skip confirmation
release:
	./scripts/release.sh \
		$(if $(VERSION),--version $(VERSION),--bump $(or $(BUMP),patch)) \
		$(if $(NOTES),--notes "$(NOTES)") \
		$(if $(NOTES_FILE),--notes-file $(NOTES_FILE)) \
		$(if $(YES),--yes)

## Build, sign & notarize a release into dist/ without tagging or uploading
release-dry:
	./scripts/release.sh --no-publish $(if $(VERSION),--version $(VERSION),--bump $(or $(BUMP),patch)) --yes

## Clean build artifacts
clean:
	rm -rf DerivedData dist Chiffres.xcodeproj Packages/ChiffresKit/.build
