# Mycelium agent/resource base image (reference build).
#
# Image contract (components/mycelium-service/component.md): allowlisted
# images MUST provide tailcat, curl, jq, socat on PATH, the supervisor at
# /usr/local/bin/mycelium-supervisor, and the sandbox policy at
# /etc/openshell/policy.yaml. The policy allows the supervisor's curl to
# reach the Mycelium endpoint on the gateway host (host.openshell.internal)
# and tailcat's HTTPS to tailcat.dev + the DERP relays (*.ipn.dev); tunnels
# are DERP-relayed because UDP hole-punching cannot leave the mediated
# sandbox.
FROM ubuntu:24.04

RUN apt-get update \
  && apt-get install -y --no-install-recommends curl jq socat ca-certificates \
  && rm -rf /var/lib/apt/lists/*

ADD https://github.com/tailscale/tailcat/releases/download/v0.8.0/tailcat_0.8.0_linux_amd64.tar.gz /tmp/tailcat.tar.gz
RUN tar -xzf /tmp/tailcat.tar.gz -C /usr/local/bin tailcat \
  && rm /tmp/tailcat.tar.gz \
  && chmod +x /usr/local/bin/tailcat

COPY mycelium-supervisor /usr/local/bin/mycelium-supervisor
RUN chmod 755 /usr/local/bin/mycelium-supervisor

COPY policy.yaml /etc/openshell/policy.yaml
RUN chmod 644 /etc/openshell/policy.yaml

# The sandbox policy only makes /tmp writable; keep tool state there.
# ubuntu:24.04 ships a non-root `ubuntu` user at UID 1000 — use it.
ENV HOME=/tmp
USER ubuntu
