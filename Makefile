# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

.ONESHELL:
.PHONY: clean test all entry rmi verify entries rubocop
.SHELLFLAGS := -e -o pipefail -c
SHELL := bash

export

all: rubocop verify entries

rubocop:
	bundle exec rubocop

test: target/docker-image.txt
	img=$$(cat target/docker-image.txt)
	docker run --rm --entrypoint '/bin/bash' "$${img}" -c 'bundle exec judges test --disable live --lib /action/lib /action/judges' || rc=$$?
	echo "$${rc:-0}" > target/test.exit

entry: target/docker-image.txt
	./test-action.sh "$$(cat $<)" || rc=$$?
	echo "$${rc:-0}" > target/entry.exit

# Wait for the consumers included in this invocation before removing their image.
checks = $(if $(filter all verify,$(or $(MAKECMDGOALS),all)),test entry,$(filter test entry,$(MAKECMDGOALS)))
rmi: target/docker-image.txt $(checks)
	img=$$(cat $<)
	docker rmi "$${img}"
	rm "$<"

entries:
	./makes/entries.sh

verify: rmi
	e1=$$(cat target/test.exit)
	test "$${e1}" = "0"
	e2=$$(cat target/entry.exit)
	test "$${e2}" = "0"

target/docker-image.txt: Makefile Dockerfile entry.sh Gemfile Gemfile.lock $(shell find lib judges)
	mkdir -p "$$(dirname $@)"
	docker build -t judges-action "$$(pwd)"
	docker build -t judges-action -q "$$(pwd)" > "$@"

clean:
	rm -rf target
