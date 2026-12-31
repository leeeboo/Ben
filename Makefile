PROJECT := Ben.xcodeproj
SCHEME := Ben
DESTINATION := platform=macOS,arch=arm64
DERIVED_DATA := build/DerivedData
DEBUG_APP := $(DERIVED_DATA)/Build/Products/Debug/Ben.app
RELEASE_APP := $(DERIVED_DATA)/Build/Products/Release/Ben.app

.PHONY: generate build release run test clean

generate:
	./scripts/prepare-opencc.sh
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED_DATA) CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-" build

release: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination '$(DESTINATION)' -derivedDataPath $(DERIVED_DATA) CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-" build

run: build
	open $(DEBUG_APP)

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED_DATA) CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-" test

clean:
	rm -rf build $(PROJECT)
