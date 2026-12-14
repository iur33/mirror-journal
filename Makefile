SHELL := /bin/bash
.DEFAULT_GOAL := build
OUT := .build
FLAGS := -swift-version 5 -parse-as-library
CORE := Sources/Settings.swift Sources/Journal.swift
BRIDGE := Sources/Keychain/KeyPolicy.h
NATIVE := -import-objc-header $(BRIDGE) $(OUT)/policy.o
COMMON := $(CORE) Sources/Local.swift Sources/Signer.swift Sources/Google.swift Sources/Entry.swift
WRITERS := $(COMMON) Sources/Input.swift
TEST_SRC := $(CORE) Sources/Trial.swift Tests/Offline.swift
BINS := $(OUT)/codex-writer $(OUT)/antigravity-writer $(OUT)/journal-admin

.PHONY: build test demo install audit clean
build: $(BINS)

$(OUT):
	mkdir -p $@

$(OUT)/policy.o: Sources/Keychain/KeyPolicy.c $(BRIDGE) | $(OUT)
	clang -Wno-deprecated-declarations -c $< -o $@

$(OUT)/codex-writer: $(WRITERS) $(OUT)/policy.o
	swiftc $(FLAGS) $(NATIVE) $(WRITERS) -o $@
	codesign --force --sign - --options runtime --identifier local.mirrorjournal.codex $@

$(OUT)/antigravity-writer: $(WRITERS) $(OUT)/policy.o
	swiftc $(FLAGS) $(NATIVE) -D ANTIGRAVITY $(WRITERS) -o $@
	codesign --force --sign - --options runtime --identifier local.mirrorjournal.antigravity $@

$(OUT)/journal-admin: $(COMMON) Sources/Trial.swift $(OUT)/policy.o
	swiftc $(FLAGS) $(NATIVE) -D ADMIN $(COMMON) Sources/Trial.swift -o $@
	codesign --force --sign - --options runtime --identifier local.mirrorjournal.admin $@

$(OUT)/test-codex: $(TEST_SRC) | $(OUT)
	swiftc $(FLAGS) $(TEST_SRC) -o $@

$(OUT)/test-antigravity: $(TEST_SRC) | $(OUT)
	swiftc $(FLAGS) -D ANTIGRAVITY $(TEST_SRC) -o $@

test: build $(OUT)/test-codex $(OUT)/test-antigravity
	@$(OUT)/test-codex
	@$(OUT)/test-antigravity
	@$(OUT)/codex-writer self-check
	@$(OUT)/antigravity-writer self-check
	@for f in $(BINS); do codesign --verify --strict "$$f" || exit 1; done
	@for f in $(OUT)/codex-writer $(OUT)/antigravity-writer; do test "$$("$$f" unsupported-operation)" = UNKNOWN_OPERATION || exit 1; done
	@/bin/bash Tests/Install.sh

demo: $(OUT)/test-codex
	@$(OUT)/test-codex --demo

install: test
	@/bin/bash scripts/install.sh

audit:
	@python3 -B scripts/audit.py

clean:
	rm -rf -- $(OUT)
