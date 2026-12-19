SCRATCH_DIR ?= /tmp/fuzzyfinder-build

.PHONY: build test test-release dmg verify clean

build:
	swift build --scratch-path $(SCRATCH_DIR)

test:
	swift test --scratch-path $(SCRATCH_DIR)

test-release:
	swift test -c release --scratch-path $(SCRATCH_DIR)

dmg:
	SCRATCH_DIR=$(SCRATCH_DIR) ./scripts/build_dmg.sh

verify: dmg
	./scripts/verify_dmg.sh

clean:
	rm -rf dist $(SCRATCH_DIR) .build
