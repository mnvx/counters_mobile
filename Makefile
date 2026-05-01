FLUTTER ?= flutter
APK_DIR := build/app/outputs/flutter-apk

.PHONY: help get clean analyze icons apk apk-split aab debug install run doctor

help:
	@echo "Targets:"
	@echo "  make get        - flutter pub get"
	@echo "  make clean      - flutter clean"
	@echo "  make analyze    - flutter analyze"
	@echo "  make icons      - regenerate launcher icons from logo.png"
	@echo "  make apk        - release APK (universal)"
	@echo "  make apk-split  - release APKs split per ABI"
	@echo "  make aab        - release App Bundle (.aab) for Play Store"
	@echo "  make debug      - debug APK"
	@echo "  make install    - install last build to connected device"
	@echo "  make run        - run on connected device (debug, hot reload)"
	@echo "  make doctor     - flutter doctor"

get:
	$(FLUTTER) pub get

clean:
	$(FLUTTER) clean

analyze:
	$(FLUTTER) analyze

icons: get
	$(FLUTTER) pub run flutter_launcher_icons

apk: get
	$(FLUTTER) build apk --release
	@echo "==> $(APK_DIR)/app-release.apk"

apk-split: get
	$(FLUTTER) build apk --release --split-per-abi
	@ls -lh $(APK_DIR)/*.apk

aab: get
	$(FLUTTER) build appbundle --release
	@echo "==> build/app/outputs/bundle/release/app-release.aab"

debug: get
	$(FLUTTER) build apk --debug
	@echo "==> $(APK_DIR)/app-debug.apk"

install:
	$(FLUTTER) install

run:
	$(FLUTTER) run

doctor:
	$(FLUTTER) doctor
