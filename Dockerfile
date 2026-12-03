# syntax=docker/dockerfile:1

FROM hexpm/elixir:1.19.5-erlang-28.5.0.1-debian-bookworm-20261123-slim AS build

ENV MIX_ENV=prod \
    LANG=C.UTF-8

WORKDIR /build

RUN mix local.hex --force && mix local.rebar --force

COPY elixir/mix.exs elixir/mix.lock ./
RUN mix deps.get --only prod

COPY elixir/ ./
RUN mix escript.build

FROM hexpm/elixir:1.19.5-erlang-28.5.0.1-debian-bookworm-20261123-slim

ENV LANG=C.UTF-8 \
    HOME=/home/symphony \
    MIX_ENV=prod

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        nodejs \
        npm \
        openssh-client \
    && rm -rf /var/lib/apt/lists/* \
    && npm install -g @openai/codex@0.173.0 \
    && npm cache clean --force

RUN useradd --create-home --home-dir /home/symphony --shell /bin/bash symphony \
    && mkdir -p /app /data/log /data/workspaces /home/symphony/.codex \
    && chown -R symphony:symphony /app /data /home/symphony

WORKDIR /app

COPY --from=build --chown=symphony:symphony /build/bin/symphony /app/bin/symphony
COPY --chown=symphony:symphony deploy/WORKFLOW.md /app/WORKFLOW.md

USER symphony

EXPOSE 4000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD curl -fsS http://127.0.0.1:4000/healthz || exit 1

CMD ["/app/bin/symphony", "--i-understand-that-this-will-be-running-without-the-usual-guardrails", "--logs-root", "/data/log", "--port", "4000", "/app/WORKFLOW.md"]
