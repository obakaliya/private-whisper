.PHONY: setup test build install run clean

setup:
	uv sync

test:
	uv run python -m unittest discover -s tests -v

build:
	./scripts/install-app.sh

install:
	./scripts/install.sh

run:
	open -n -a "/Applications/Private Whisper.app"

clean:
	find src tests -type d -name __pycache__ -exec rm -rf {} +
