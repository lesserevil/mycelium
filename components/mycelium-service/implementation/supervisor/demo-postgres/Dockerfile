# Demo-postgres variant of the Mycelium base image: the base contract
# (tailcat, curl, jq, supervisor, policy) plus a local postgres served on
# 127.0.0.1:5432 for the connection-port live evidence. The wrapper at the
# supervisor path starts postgres, then execs the real supervisor.
FROM mycelium/agent-base:0.1

USER root
RUN apt-get update \
  && apt-get install -y --no-install-recommends postgresql \
  && rm -rf /var/lib/apt/lists/* \
  && mv /usr/local/bin/mycelium-supervisor /usr/local/bin/mycelium-supervisor.real

COPY pg-supervisor-wrapper /usr/local/bin/mycelium-supervisor
RUN chmod 755 /usr/local/bin/mycelium-supervisor

USER ubuntu
