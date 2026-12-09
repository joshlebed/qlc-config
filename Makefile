MODES := red blue green yellow orange cyan purple pink white off fade reactive

.PHONY: help deploy
.PHONY: qlc-install qlc-start qlc-stop qlc-restart qlc-status qlc-logs qlc-gui
.PHONY: install start stop restart status logs gui
.PHONY: $(MODES) list
.PHONY: sync lint format typecheck test check clean

# =============================================================================
# Help
# =============================================================================

help:
	@echo "QLC+ Lighting Control"
	@echo "====================="
	@echo ""
	@echo "PUBLISH (from any checkout with a deploy.local.mk):"
	@echo "  make deploy          check, push, pull on the server, restart qlcplus, verify :9999"
	@echo ""
	@echo "SERVICES (systemd, run ON the server):"
	@echo "  make {install,start,stop,restart,status,logs,gui}   (also as qlc-*)"
	@echo ""
	@echo "LIGHT CONTROL:"
	@echo "  make red|blue|green|yellow|orange|cyan|purple|pink|white|off|fade"
	@echo "  make list            List all QLC+ functions"
	@echo "  make reactive        Start the beat-reactive chaser (needs a MIDI beat source)"
	@echo ""
	@echo "DEVELOPMENT:"
	@echo "  make sync            Install dependencies"
	@echo "  make check           Lint gate + ty type checker + tests"
	@echo "  make test            Run the client tests (local fake QLC+ server)"
	@echo "  make lint            Run ruff linter"
	@echo "  make format          Format code with ruff"
	@echo "  make clean           Remove cache files"

# =============================================================================
# QLC+ Service Management
# =============================================================================

qlc-install:
	@./qlc-service.sh install

qlc-start:
	@./qlc-service.sh start

qlc-stop:
	@./qlc-service.sh stop

qlc-restart:
	@./qlc-service.sh restart

qlc-status:
	@./qlc-service.sh status

qlc-logs:
	@./qlc-service.sh logs

qlc-gui:
	@./qlc-service.sh gui

install: qlc-install
start: qlc-start
stop: qlc-stop
restart: qlc-restart
status: qlc-status
logs: qlc-logs
gui: qlc-gui

# =============================================================================
# Light Control
# =============================================================================

$(MODES):
	@uv run qlc $@

list:
	@uv run qlc --list

# =============================================================================
# Development
# =============================================================================

sync:
	uv sync --dev --all-extras

# ruff, ty and pytest live in the `dev` extra; --extra dev makes these work
# without a prior `make sync`.
lint:
	uv run --extra dev ruff check .

format:
	uv run --extra dev ruff format .
	uv run --extra dev ruff check --fix .

typecheck:
	uv run --extra dev ty check qlcplus/

test:
	uv run --extra dev pytest -q

# The shared ../homelab/scripts/check.sh (ruff with this repo's config,
# shellcheck, repo conventions) when this repo is checked out alongside it,
# otherwise ruff alone; then the type checker and the tests.
check:
	@if [ -x ../homelab/scripts/check.sh ]; then ../homelab/scripts/check.sh "$(CURDIR)"; \
	else $(MAKE) --no-print-directory lint; fi
	@$(MAKE) --no-print-directory typecheck test

clean:
	rm -rf .venv __pycache__ qlcplus/__pycache__ tests/__pycache__ .pytest_cache .ty .ruff_cache

# =============================================================================
# Publish: check, push, pull on the server, restart the daemon, verify. The
# target host lives in a gitignored deploy.local.mk (see deploy.local.mk.example).
-include deploy.local.mk
DEPLOY_HOST ?=
DEPLOY_DIR ?=
deploy: check
	@test -n "$(DEPLOY_HOST)" || { echo "set DEPLOY_HOST/DEPLOY_DIR in deploy.local.mk (copy deploy.local.mk.example)"; exit 2; }
	@echo "→ git push origin main"
	git push origin main
	@echo "→ ssh $(DEPLOY_HOST): pull + restart qlcplus"
	ssh $(DEPLOY_HOST) "cd $(DEPLOY_DIR) && \
	  git pull --rebase origin main && \
	  sudo systemctl restart qlcplus && \
	  sleep 4 && \
	  systemctl is-active qlcplus && \
	  ss -tln | grep -q ':9999 ' && echo '✓ qlcplus active, WebSocket :9999 listening'"
	@echo "note: client machines consume this package from git; re-install it there if qlcplus/ (the client) changed"
