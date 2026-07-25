#!/bin/sh
set -u

usage() {
  echo "Usage: $0 a <proxy-port> | b <relay-port> [codex-command]" >&2
  exit 2
}

[ "$#" -ge 2 ] || usage
role=$1
port=$2
codex_command=${3:-codex}

case "$port" in
  ''|*[!0-9]*) echo "Port must be numeric" >&2; exit 2 ;;
esac

if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
  echo "Port must be between 1 and 65535" >&2
  exit 2
fi

echo "role=$role"
echo "loopback_port=$port"

if command -v ss >/dev/null 2>&1; then
  if listeners=$(ss -lnt 2>/dev/null); then
    if printf '%s\n' "$listeners" | awk '{print $4}' | grep -Eq "(^|:)$port$"; then
      echo "listener=present"
    else
      echo "listener=absent"
    fi
  else
    echo "listener=unknown (ss permission denied)"
  fi
else
  echo "listener=unknown (ss unavailable)"
fi

proxy="http://127.0.0.1:$port"
for url in https://api.openai.com https://chatgpt.com; do
  if command -v curl >/dev/null 2>&1; then
    curl -sS -o /dev/null --proxy "$proxy" \
      --connect-timeout 10 --max-time 30 \
      -w "url=$url code=%{http_code} connect=%{time_connect} tls=%{time_appconnect} first=%{time_starttransfer} total=%{time_total}\n" \
      "$url" || echo "url=$url request=failed"
  fi
done

if [ "$role" = "b" ]; then
  echo "codex_path=$(command -v "$codex_command" 2>/dev/null || echo missing)"
  "$codex_command" --version 2>/dev/null || true
  "$codex_command" login status 2>/dev/null || true
  if [ -f "$HOME/.codex/auth.json" ]; then
    stat -c 'auth_file=present mode=%a owner=%U size=%s' "$HOME/.codex/auth.json"
  else
    echo "auth_file=absent"
  fi
  session_count=$(find "$HOME/.codex/sessions" -type f 2>/dev/null | wc -l)
  echo "session_files=$session_count"
elif [ "$role" != "a" ]; then
  usage
fi
