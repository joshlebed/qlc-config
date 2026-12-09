`README.md` is the human-facing overview (what this is, setup, usage); open it when a task needs those details.

# agent notes for qlc-config

## deployed on

Two roles: the **server** (a Linux box running the QLC+ daemon headless via
systemd, WebSocket API on `:9999`, USB-DMX attached) and **clients** (any
machine importing the `qlcplus` package — e.g. a keypad service — with
`QLCPLUS_HOST` pointing at the server).

## quick reference

- **Run `make`** to see all available commands.
- **Control lights**: `make red`, `make blue`, `make fade`, `make off`.
- **Service management**: `make start`, `make stop`, `make status`.
- **Development**: `make check` runs the lint gate (ruff, shellcheck), the ty
  type checker and `make test` (the client against a local fake QLC+ WebSocket
  server; no hardware). `make deploy` runs it first.
- **Client changes reach consumers separately**: they install the `qlcplus`
  package from git, so after pushing a change under `qlcplus/`, re-install it
  on each client machine. Keep the client backward compatible — new parameters
  get defaults — so a consumer on the previous version keeps working.
- **The beat-detection service** (the MIDI source for `reactive` mode) lives on
  the `plp-beat-on-hold` branch, not on `main`.

## key gotchas

1. **WebSocket startup delay**: After `make restart`, wait ~3 seconds before
   sending commands. The WebSocket server takes time to initialize.

2. **Project file reload**: QLC+ only reads `spotlight.qxw` at startup. After
   editing it, run `make restart` to apply changes.

3. **Systemd security**: Don't add `ProtectSystem=strict` or
   `ProtectHome=read-only` to the service file — they break QLC+'s web server
   initialization.

4. **Function IDs**: Defined in `spotlight.qxw`. Use `make list` to see current
   mappings. The `MODES` dict in `qlcplus/__init__.py` must match.

5. **Mutual exclusivity**: QLC+ Solo Frames don't enforce mutual exclusion via
   WebSocket — only via GUI clicks. The client must stop other functions before
   starting a new one; `set_mode` in `qlcplus/__init__.py` does.

6. **The unit file is a template.** `qlcplus.service` carries `@USER@` and
   `@REPO_DIR@`; `make install` renders them for the invoking user and this
   checkout. `make deploy` restarts the daemon but does not reinstall the unit:
   after editing it, run `make install` on the server.

## production-critical reminder

The QLC+ server is what the household's keypad service and lighting automations
talk to. Breaking the systemd unit or the
WebSocket port can cascade into "lights stop responding to the keypad / HA".
