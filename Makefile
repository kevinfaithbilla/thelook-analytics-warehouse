# One-command workflow for the theLook analytics warehouse.
#   make setup   -> virtualenv + dbt + packages
#   make all     -> lint, build (models + tests), docs, results
#
# Snowflake (second target, see scripts/snowflake/README.md):
#   make setup-sf          -> add dbt-snowflake + loader libraries
#   make sf-check          -> test the key-pair connection
#   make sf-load           -> BigQuery snapshot -> Parquet -> Snowflake RAW, verified
#   make build-sf          -> dbt build on Snowflake
#   make build-bq-snapshot -> dbt build on BigQuery from the same snapshot
#   make compare           -> side-by-side results into README
# Settings come from .env (copy .env.example).

SHELL := /bin/bash
-include .env
export

VENV      ?= .venv
PY        := $(VENV)/bin/python
DBT       := $(VENV)/bin/dbt
SQLFLUFF  := $(VENV)/bin/sqlfluff
TARGET    ?= dev
DBT_FLAGS := --profiles-dir profiles --target $(TARGET)

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

.PHONY: setup
setup: ## Create .venv, install dbt + sqlfluff, install dbt packages
	@test -n "$(GCP_PROJECT_ID)" || (echo "Set GCP_PROJECT_ID in .env first (cp .env.example .env)"; exit 1)
	test -d $(VENV) || python3 -m venv $(VENV)
	$(PY) -m pip install --upgrade pip -q
	$(PY) -m pip install -r requirements.txt -q
	$(DBT) deps $(DBT_FLAGS)
	@echo "Setup done. If you haven't yet: make auth"

.PHONY: auth
auth: ## Log in to Google Cloud for local runs (opens a browser)
	gcloud auth application-default login --scopes=https://www.googleapis.com/auth/bigquery,https://www.googleapis.com/auth/cloud-platform

.PHONY: debug
debug: ## Check the BigQuery connection
	$(DBT) debug $(DBT_FLAGS)

.PHONY: freshness
freshness: ## Check source freshness (warnings don't fail)
	$(DBT) source freshness $(DBT_FLAGS) || true

.PHONY: lint
lint: ## Lint SQL with sqlfluff
	$(SQLFLUFF) lint models tests analyses

.PHONY: fix
fix: ## Auto-fix SQL style issues
	$(SQLFLUFF) fix models tests analyses

.PHONY: build
build: ## Build seeds + models and run every test (dbt build)
	$(DBT) build $(DBT_FLAGS)

.PHONY: test
test: ## Run tests only
	$(DBT) test $(DBT_FLAGS)

.PHONY: docs
docs: ## Generate the dbt docs site (single static file in target/)
	$(DBT) docs generate $(DBT_FLAGS) --static

.PHONY: docs-serve
docs-serve: ## Generate and open the dbt docs site locally
	$(DBT) docs generate $(DBT_FLAGS)
	$(DBT) docs serve $(DBT_FLAGS)

.PHONY: results
results: ## Write measured results of the last build into docs/results.md and README
	$(PY) scripts/collect_results.py --update-readme

.PHONY: all
all: lint build results docs ## Lint, build + test, record results, generate docs

# ---------------------------------------------------------------------
# Snowflake target
# ---------------------------------------------------------------------
.PHONY: setup-sf
setup-sf: ## Install dbt-snowflake and the BigQuery->Snowflake loader libraries
	test -d $(VENV) || python3 -m venv $(VENV)
	$(PY) -m pip install -r requirements-snowflake.txt -q

.PHONY: sf-check
sf-check: ## Check the Snowflake key-pair connection (script + dbt debug)
	$(PY) scripts/snowflake/check_connection.py
	$(DBT) debug --profiles-dir profiles --target snowflake

.PHONY: sf-load
sf-load: ## Snapshot theLook in BigQuery, load it into Snowflake RAW, verify counts
	$(PY) scripts/snowflake/load_raw.py

.PHONY: build-sf
build-sf: ## dbt build on Snowflake (artifacts in target/snowflake)
	$(DBT) build --profiles-dir profiles --target snowflake --target-path target/snowflake

.PHONY: build-bq-snapshot
build-bq-snapshot: ## dbt build on BigQuery from the same snapshot (artifacts in target/bigquery)
	$(DBT) build --profiles-dir profiles --target bigquery --target-path target/bigquery \
		--vars '{thelook_source: snapshot}'

.PHONY: compare
compare: ## Compare the two builds and write the README section
	$(PY) scripts/compare_targets.py --update-readme

.PHONY: clean
clean: ## Remove dbt build artifacts
	$(DBT) clean $(DBT_FLAGS)
