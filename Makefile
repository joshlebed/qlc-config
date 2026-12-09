.PHONY: help deploy
.PHONY: qlc-install qlc-start qlc-stop qlc-restart qlc-status qlc-logs qlc-gui
.PHONY: install start stop restart status logs gui
.PHONY: red blue green yellow orange cyan purple pink white off fade reactive list
.PHONY: sync lint format check clean

# =============================================================================
# Help
# =============================================================================

help:
	@echo "QLC+ Lighting Control"
	@echo "====================="
	@echo ""
	@echo "PUBLISH (run from laptop):"
	@echo "  make deploy          Push + ssh-pull on the server + restart qlcplus (needs deploy.local.mk)"
	@echo ""
	@echo "SERVICES (systemd, run ON the server):"
	@echo "  make qlc-{install,start,stop,restart,status,logs,gui}"
	@echo "  (also: make {install,start,stop,restart,status,logs,gui} — standard"
	@echo "         standard verbs; aliased to qlc-*)"
	@echo ""
	@echo "LIGHT CONTROL:"
	@echo "  make red|blue|green|yellow|orange|cyan|purple|pink|white|off|fade"
	@echo "  make list            List all QLC+ functions"
	@echo "  make reactive        Start the beat-reactive chaser (needs a MIDI beat source)"
	@echo ""
	@echo "DEVELOPMENT:"
	@echo "  make sync            Install dependencies"
	@echo "  make lint            Run ruff linter"
	@echo "  make format          Format code with ruff"
	@echo "  make check           lint + ty type checker"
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

# Standard verbs (aliased to qlc-*). Lets `make restart` mean "restart
# the service" consistently across child repos.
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

red:
	@uv run python ws_control.py red

blue:
	@uv run python ws_control.py blue

green:
	@uv run python ws_control.py green

yellow:
	@uv run python ws_control.py yellow

orange:
	@uv run python ws_control.py orange

cyan:
	@uv run python ws_control.py cyan

purple:
	@uv run python ws_control.py purple

pink:
	@uv run python ws_control.py pink

white:
	@uv run python ws_control.py white

off:
	@uv run python ws_control.py off

fade:
	@uv run python ws_control.py fade

reactive:
	@uv run python ws_control.py reactive

list:
	@uv run python ws_control.py --list

# =============================================================================
# Development
# =============================================================================

sync:
	uv sync --dev --all-extras

# ruff and ty live in the `dev` extra; --extra dev makes these work without a
# prior `make sync`. There is no test suite in this repo, so there is no `test`
# target: add one (and run it from `check`) together with the first test.
lint:
	uv run --extra dev ruff check .

format:
	uv run --extra dev ruff format .
	uv run --extra dev ruff check --fix .

check: lint
	uv run --extra dev ty check qlcplus/

clean:
	rm -rf .venv __pycache__ qlcplus/__pycache__ .pytest_cache .ty .ruff_cache

# =============================================================================
# Publish: push, pull on the server, restart the daemon, verify. The target host
# lives in a gitignored deploy.local.mk (see deploy.local.mk.example).
-include deploy.local.mk
DEPLOY_HOST ?=
DEPLOY_DIR ?=
deploy:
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

