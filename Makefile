.PHONY: build eval

export MURMUR_EVAL_PROMPT_FILE := $(value PROMPT_FILE)
export MURMUR_EVAL_PROMPT := $(value PROMPT)
export MURMUR_EVAL_FIXTURE := $(value FIXTURE)
export MURMUR_EVAL_LIMIT := $(value LIMIT)

build:
	CLANG_MODULE_CACHE_PATH="$${CLANG_MODULE_CACHE_PATH:-$(CURDIR)/.cache/clang-modules}" ./Build.command --no-launch

eval:
	python3 -B Tests/evaluate_cleanup.py
