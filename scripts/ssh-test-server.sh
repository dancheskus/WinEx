#!/bin/bash
# A throwaway SSH server for scripts/run-scenario.sh ssh: OpenSSH in Docker on 127.0.0.1:2222,
# user winex, password secret1, this Mac's ~/.ssh/id_ed25519.pub accepted. Its home (/config) has
# projects/readme.txt and a folder named "a,b".
#   scripts/ssh-test-server.sh          start (again: fresh, with new host keys)
#   scripts/ssh-test-server.sh stop     remove it
# The scenario writes the server's key to ~/.ssh/known_hosts and a password to the keychain;
# `stop` takes both out again.
set -euo pipefail
NAME=winex-sshtest
if [ "${1:-}" = "stop" ]; then
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  ssh-keygen -R "[127.0.0.1]:2222" -f ~/.ssh/known_hosts >/dev/null 2>&1 || true
  security delete-internet-password -s 127.0.0.1 -a winex -r "ssh " >/dev/null 2>&1 || true
  echo "stopped"
  exit 0
fi
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" -p 127.0.0.1:2222:2222 -e PUID=1000 -e PGID=1000 -e USER_NAME=winex \
  -e PASSWORD_ACCESS=true -e USER_PASSWORD=secret1 -e PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)" \
  lscr.io/linuxserver/openssh-server:latest >/dev/null
for _ in $(seq 1 30); do nc -z 127.0.0.1 2222 2>/dev/null && break; sleep 1; done
sleep 3
# (No OpenSSH penalties for the scenario's failed logins on purpose)
docker exec "$NAME" sh -c 'echo "PerSourcePenalties no" >> /config/sshd/sshd_config && kill -HUP $(cat /config/sshd.pid)' || true
docker exec "$NAME" sh -c 'mkdir -p /config/projects "/config/a,b" && echo hello > /config/projects/readme.txt && chown -R 1000:1000 /config/projects "/config/a,b"'
echo "winex@127.0.0.1:2222 ready"
