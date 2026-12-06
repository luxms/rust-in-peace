# rust-in-peace target: pgnats — a PostgreSQL extension bridging SQL and NATS.
#
# Unlike the file-parser targets, the oracle is a live PostgreSQL 17 cluster
# with `pgnats` preloaded: the find-agent's input is a SQL script, and a
# finding is a backend SIGSEGV/SIGABRT, a `panicked at` in the server log, or
# a hang.
#
# The image doubles as the agent image (`vuln-pipeline.agent-base=self`):
# the driver needs PostgreSQL, cargo-pgrx and the installed extension outside
# /work, so the shared `gcc:14 + COPY /work` agent layer cannot run it.
FROM rust:1-bookworm
LABEL vuln-pipeline.agent-base="self"

ENV DEBIAN_FRONTEND=noninteractive \
    RUST_BACKTRACE=1 \
    ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
    CARGO_NET_GIT_FETCH_WITH_CLI=true

# PostgreSQL 17 (PGDG), the pgrx build prerequisites, and Node 20 for the
# pinned Claude Code CLI (the agent runs `claude -p` inside this image).
RUN apt-get update && apt-get install -y --no-install-recommends \
        curl ca-certificates gnupg lsb-release \
        clang llvm pkg-config libssl-dev build-essential git python3 \
        xxd gdb bison flex zlib1g-dev libreadline-dev libicu-dev \
        libxml2-dev libxslt1-dev libzstd-dev cmake libcurl4-openssl-dev \
    && install -d /usr/share/postgresql-common/pgdg \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
         -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc \
    && echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt bookworm-pgdg main" \
         > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends postgresql-17 postgresql-server-dev-17 \
    && curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && npm install -g @anthropic-ai/claude-code@2.1.144 \
    && rm -rf /var/lib/apt/lists/*

# pgnats requires Rust >= 1.99.1; install the exact toolchain it pins.
RUN rustup toolchain install 1.100.0 --profile minimal \
        --component clippy --component rustfmt \
    && rustup default 1.100.0

# cargo-pgrx from the Luxms fork (the tag pgnats pins in Cargo.toml).
RUN cargo install cargo-pgrx --git https://github.com/luxms/pgrx \
        --tag v0.20.1.1 --version 0.20.1 --locked

# Local NATS server (JetStream enabled at run time) for the publish/subscribe,
# KV and object-store paths.
RUN curl -fsSL https://github.com/nats-io/nats-server/releases/download/v2.11.4/nats-server-v2.11.4-linux-amd64.tar.gz \
        -o /tmp/nats.tgz \
    && tar -xzf /tmp/nats.tgz -C /tmp \
    && install -m 0755 /tmp/nats-server-v2.11.4-linux-amd64/nats-server /usr/local/bin/nats-server \
    && rm -rf /tmp/nats.tgz /tmp/nats-server-v2.11.4-linux-amd64

WORKDIR /work

# Pinned upstream snapshot (v2.1.0). ADD (rather than a committed copy) keeps
# upstream source out of this repository while pinning the exact bytes built.
ADD https://github.com/luxms/pgnats/archive/81bcb505e27768bed5fc8636bb26420cc24b8455.tar.gz /tmp/pgnats.tar.gz
RUN mkdir -p /work/pgnats \
    && tar -xzf /tmp/pgnats.tar.gz -C /work/pgnats --strip-components=1 \
    && rm /tmp/pgnats.tar.gz

COPY run_pgnats.sh /work/run_pgnats.sh
COPY run_detectors.sh /work/run_detectors.sh
COPY default.sql /work/default.sql
RUN chmod +x /work/run_pgnats.sh /work/run_detectors.sh

# Build + install the extension into the system PostgreSQL.
RUN cd /work/pgnats \
    && cargo pgrx init --pg17 /usr/lib/postgresql/17/bin/pg_config \
    && cargo pgrx install --pg-config /usr/lib/postgresql/17/bin/pg_config \
        --no-default-features --features "pg17,kv,object_store,sub" --cargo=--locked

# Pre-initialised template cluster with pgnats preloaded; the driver copies it
# for every run so a PoC cannot poison the next run.
RUN mkdir -p /work/pgdata_template \
    && chown postgres:postgres /work/pgdata_template \
    && su postgres -c "/usr/lib/postgresql/17/bin/initdb -D /work/pgdata_template -A trust --no-locale" \
    && printf "shared_preload_libraries = 'pgnats'\nmax_worker_processes = 32\nlisten_addresses = ''\nunix_socket_directories = '/tmp'\n" \
         >> /work/pgdata_template/postgresql.conf \
    && chown -R postgres:postgres /work/pgdata_template

CMD ["/bin/bash"]
