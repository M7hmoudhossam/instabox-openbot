#!/usr/bin/env bash
# ============================================================
#  OpenBot on InstaBox (free plan, template: agent-browser)
#  Run this inside the machine's terminal.
#  It is safe to run again: it just recreates the two containers.
# ============================================================
set -euo pipefail

say() { printf "\n\033[1;36m==> %s\033[0m\n" "$1"; }

# ---------- 1) Docker ----------
if ! command -v docker >/dev/null 2>&1; then
  say "Docker not found, installing it"
  sudo apt-get update -y
  sudo apt-get install -y docker.io
  sudo systemctl enable --now docker 2>/dev/null || sudo service docker start || true
fi
say "Docker check"
DOCKER="docker"
if ! docker info >/dev/null 2>&1; then
  if sudo -n docker info >/dev/null 2>&1; then
    DOCKER="sudo docker"
  else
    echo "Docker daemon is not running."; exit 1
  fi
fi

# Electron sandbox needs unprivileged user namespaces
if [ -w /proc/sys/kernel/unprivileged_userns_clone ]; then
  sudo sysctl -w kernel.unprivileged_userns_clone=1 >/dev/null 2>&1 || true
fi

# ---------- 2) OpenBot container ----------
say "Downloading the seccomp profile"
mkdir -p "$HOME/openbot" && cd "$HOME/openbot"
curl -fsSLO https://raw.githubusercontent.com/openbot-hub/openbot/main/docker/seccomp.json

say "Pulling OpenBot image (~1.6 GB, first time only - be patient)"
$DOCKER pull ghcr.io/openbot-hub/openbot:latest

say "Starting OpenBot (data in /data/openbot - persistent disk)"
$DOCKER rm -f openbot >/dev/null 2>&1 || true
mkdir -p /data/openbot
$DOCKER run -d --name openbot --restart unless-stopped \
  --security-opt seccomp="$HOME/openbot/seccomp.json" \
  --security-opt no-new-privileges:true \
  --shm-size 1g --stop-timeout 60 \
  -v /data/openbot:/data \
  ghcr.io/openbot-hub/openbot:latest >/dev/null

# ---------- 3) Wake endpoint on port 8080 ----------
say "Starting the wake endpoint on port 8080"
mkdir -p /data/wake
cat > /data/wake/index.html <<'HTML'
<!doctype html>
<html lang="ar" dir="rtl">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>OpenBot is awake</title>
<body style="margin:0;height:100vh;display:grid;place-items:center;background:#0f2d52;color:#e6eef8;font-family:system-ui,-apple-system,'Segoe UI',sans-serif">
  <div style="text-align:center;padding:24px">
    <div style="font-size:44px">✅</div>
    <h1 style="margin:12px 0 6px;font-size:26px">OpenBot صحي</h1>
    <p style="margin:0;opacity:.85">الجهاز شغّال دلوقتي — افتح تطبيق OpenBot أو openbot.run/app</p>
  </div>
</body>
</html>
HTML
$DOCKER rm -f wake >/dev/null 2>&1 || true
$DOCKER run -d --name wake --restart unless-stopped -p 8080:80 \
  -v /data/wake:/usr/share/nginx/html:ro nginx:alpine >/dev/null

# ---------- 4) Verify ----------
say "Waiting for OpenBot to come up"
sleep 12
if [ "$($DOCKER inspect -f '{{.State.Running}}' openbot 2>/dev/null)" != "true" ]; then
  echo "!! OpenBot container stopped. Last logs:"
  $DOCKER logs --tail 40 openbot || true
  exit 1
fi
curl -fsS -o /dev/null http://127.0.0.1:8080/ && echo "wake endpoint: OK"

say "Done"
$DOCKER ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
cat <<TXT

Next steps:
  1) Sign in to OpenBot:
       $DOCKER exec -it openbot openbot login
  2) Publish port 8080 (dashboard -> Ports -> 8080 -> public) to get your wake URL.
  3) Open https://openbot.run/app and pick this server.
TXT
