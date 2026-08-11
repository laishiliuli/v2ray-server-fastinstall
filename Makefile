.PHONY: test syntax

test:
	bash tests/run.sh

syntax:
	find . -type f -name '*.sh' -print -exec bash -n {} \;
