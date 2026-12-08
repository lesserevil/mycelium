# Mycelium — developer and agent entry point.
# `make quickstart` runs the full setup; `docs/user/agent-quickstart.md` is the
# agent-facing guide that drives these targets, `docs/user/getting-started.md`
# explains each step in detail.

IMAGE ?= mycelium/agent-base:0.1
PG_ADMIN := sudo -n -u postgres psql -XqAt
SERVICE_DIR := components/mycelium-service/implementation
COMPONENTS := openshell-elixir mycelium-core mycelium-manage mycelium-orchestration mycelium-service mycelium-web

.PHONY: help quickstart check db migrate image test service walkthrough stop

help:
	@echo "make quickstart    check + db + migrate + image + test, then print next steps"
	@echo "make service       run the Mycelium service in the foreground (:4000)"
	@echo "make walkthrough   boot the service, run one live agent-resource handshake, verify, stay up"
	@echo "make stop          stop a running service/walkthrough"
	@echo "individual steps:  check db migrate image test"

quickstart: check db migrate image test
	@echo ""
	@echo "Setup complete. Next:"
	@echo "  make service       keep the service running on :4000"
	@echo "  make walkthrough   prove one live agent-resource connection (boots its own service)"

check:
	@elixir --version | grep -q "Elixir 1.1[89]" || { echo "Elixir 1.18+ required"; exit 1; }
	@command -v psql >/dev/null || { echo "psql not found"; exit 1; }
	@docker info >/dev/null 2>&1 || { echo "docker daemon not reachable"; exit 1; }
	@openshell status >/dev/null 2>&1 || { echo "OpenShell gateway not healthy (run: openshell status)"; exit 1; }
	@test -f $$HOME/.local/state/openshell/tls/ca.crt || { echo "missing OpenShell mTLS credentials at ~/.local/state/openshell/tls/"; exit 1; }
	@echo "prerequisites OK"

db:
	@$(PG_ADMIN) -tc "SELECT 1 FROM pg_roles WHERE rolname='mycelium'" | grep -q 1 || \
	  $(PG_ADMIN) -c "CREATE USER mycelium WITH PASSWORD 'mycelium'"
	@for database in mycelium_dev mycelium_core_test; do \
	  $(PG_ADMIN) -tc "SELECT 1 FROM pg_database WHERE datname='$$database'" | grep -q 1 || \
	  $(PG_ADMIN) -c "CREATE DATABASE $$database OWNER mycelium"; \
	done
	@psql postgresql://mycelium:mycelium@localhost/mycelium_dev -c "SELECT 1" >/dev/null || \
	  { echo "cannot connect as mycelium — check pg_hba.conf allows password auth on localhost"; exit 1; }
	@echo "databases OK"

migrate:
	cd $(SERVICE_DIR) && mix deps.get >/dev/null && \
	  mix run -e 'Ecto.Migrator.run(Mycelium.Core.Repo, Application.app_dir(:mycelium_core, "priv/repo/migrations"), :up, all: true)'
	@echo "migrations applied"

image:
	cd $(SERVICE_DIR)/supervisor && docker build -t $(IMAGE) .
	@echo "sandbox image ready: $(IMAGE)"

test:
	@failed=0; \
	for component in $(COMPONENTS); do \
	  echo "== $$component"; \
	  (cd components/$$component/implementation && mix deps.get >/dev/null && mix test) || { failed=1; break; }; \
	done; exit $$failed

service:
	cd $(SERVICE_DIR) && mix deps.get >/dev/null && mix run --no-halt

walkthrough:
	cd $(SERVICE_DIR) && mix deps.get >/dev/null && \
	  mix run --no-halt ../../../scripts/demo.exs

stop:
	-@pkill -f "[m]ix run --no-halt"
	@for i in 1 2 3 4 5 6 7 8; do \
	  pgrep -f "[m]ix run --no-halt" >/dev/null || break; \
	  sleep 1; \
	done; \
	if pgrep -f "[m]ix run --no-halt" >/dev/null; then \
	  echo "graceful shutdown timed out — sending SIGKILL"; \
	  pkill -9 -f "[m]ix run --no-halt"; \
	  for i in 1 2 3; do pgrep -f "[m]ix run --no-halt" >/dev/null || break; sleep 1; done; \
	fi; \
	if pgrep -af "[m]ix run --no-halt"; then \
	  echo "STILL RUNNING — investigate these PIDs manually"; \
	fi; \
	if ss -tln 2>/dev/null | grep -E ':4000|:4001'; then \
	  echo "STILL BOUND — see ports above"; \
	else \
	  echo "stopped: no service processes, 4000/4001 free"; \
	fi
