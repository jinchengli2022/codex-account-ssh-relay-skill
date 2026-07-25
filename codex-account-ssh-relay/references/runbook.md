# Two-host Codex account relay runbook

## Parameters

Use placeholders throughout:

```text
A_PROXY_HOST=127.0.0.1
A_PROXY_PORT=<existing HTTP or mixed proxy port>
B_SSH_HOST=<server address>
B_SSH_PORT=<SSH port>
B_SSH_USER=<user>
B_RELAY_PORT=<unused loopback port, for example 18080>
A_CODEX_HOME=<usually ~/.codex>
B_CODEX_HOME=<usually ~/.codex>
```

Do not store these values in a public repository when they identify private infrastructure.

## 1. Preflight

On A:

```bash
ss -lntp
codex --version
codex login status
test -f "$HOME/.codex/auth.json"
stat -c 'mode=%a owner=%U size=%s' "$HOME/.codex/auth.json"
curl --proxy http://127.0.0.1:<A_PROXY_PORT> \
  --connect-timeout 10 -I https://api.openai.com
```

An OpenAI HTTP error such as 401 or 421 still proves TCP, CONNECT, and TLS reachability.

Check B without changing it:

```bash
ssh -p <B_SSH_PORT> <B_USER>@<B_HOST> \
  'codex --version; codex login status; test -e ~/.codex/auth.json && stat -c "mode=%a owner=%U size=%s" ~/.codex/auth.json'
```

Do not output the auth file.

## 2. Temporary reverse tunnel

Run on A:

```bash
ssh -p <B_SSH_PORT> -N -T \
  -o ExitOnForwardFailure=yes \
  -o ServerAliveInterval=30 \
  -o ServerAliveCountMax=3 \
  -R 127.0.0.1:<B_RELAY_PORT>:127.0.0.1:<A_PROXY_PORT> \
  <B_USER>@<B_HOST>
```

This creates only a B loopback listener. Test from a second shell:

```bash
ssh -p <B_SSH_PORT> <B_USER>@<B_HOST> \
  'HTTPS_PROXY=http://127.0.0.1:<B_RELAY_PORT> curl -I --connect-timeout 10 https://chatgpt.com'
```

## 3. Determine whether auth migration is necessary

Run an actual model request through the tunnel, not only `login status`:

```bash
HTTPS_PROXY=http://127.0.0.1:<B_RELAY_PORT> \
HTTP_PROXY=http://127.0.0.1:<B_RELAY_PORT> \
codex exec --skip-git-repo-check \
  -c model_reasoning_effort='"none"' \
  'Reply with exactly: CODEX_TUNNEL_OK'
```

If it succeeds, do not replace B's auth. If the server returns `token_invalidated` or no credentials exist, migrate only with explicit authorization.

## 4. Migrate file-based auth without exposing it

This applies only when A has a file-based `auth.json`. OS keychain credentials do not have an official export workflow.

Back up B first:

```bash
ssh -p <B_SSH_PORT> <B_USER>@<B_HOST> \
  'install -d -m 700 ~/.codex/auth-backups; cp -p ~/.codex/auth.json ~/.codex/auth-backups/auth.json.before-relay'
```

Transfer to a temporary name, then install atomically:

```bash
scp -P <B_SSH_PORT> ~/.codex/auth.json \
  <B_USER>@<B_HOST>:~/.codex/auth.json.from-a

ssh -p <B_SSH_PORT> <B_USER>@<B_HOST> \
  'chmod 700 ~/.codex; chmod 600 ~/.codex/auth.json.from-a; mv ~/.codex/auth.json.from-a ~/.codex/auth.json'
```

Use the correct remote owner when connecting as a privileged deployment user. Revoke the session if B is compromised. Never commit this file.

## 5. Route only Codex on B

Create a wrapper in a directory earlier than the real binary in interactive `PATH`, commonly `~/.local/bin/codex`:

```sh
#!/bin/sh
export HTTP_PROXY=http://127.0.0.1:<B_RELAY_PORT>
export HTTPS_PROXY=http://127.0.0.1:<B_RELAY_PORT>
export http_proxy=http://127.0.0.1:<B_RELAY_PORT>
export https_proxy=http://127.0.0.1:<B_RELAY_PORT>
exec /absolute/path/to/real/codex "$@"
```

Resolve and record both paths:

```bash
bash -ic 'command -v codex; codex --version'
```

Avoid putting proxy exports in the entire B login environment unless the user explicitly requests that behavior.

## 6. Persist the A tunnel

Example user service:

```ini
[Unit]
Description=Reverse SSH proxy tunnel for Codex on server B
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/ssh -p <B_SSH_PORT> -N -T -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=yes -R 127.0.0.1:<B_RELAY_PORT>:127.0.0.1:<A_PROXY_PORT> <B_USER>@<B_HOST>
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
```

Enable it:

```bash
systemctl --user daemon-reload
systemctl --user enable --now <service-name>
systemctl --user status <service-name>
loginctl show-user "$USER" -p Linger
```

When linger is `no`, the service normally depends on A's user manager being active. Enabling linger requires appropriate local authorization:

```bash
sudo loginctl enable-linger "$USER"
```

## 7. Validate and benchmark

Record history counts before and after changes:

```bash
find ~/.codex/sessions -type f 2>/dev/null | wc -l
```

Check tunnel stability:

```bash
systemctl --user show <service-name> \
  -p ActiveState -p SubState -p NRestarts -p ExecMainStartTimestamp
```

Measure five unauthenticated backend connections on both hosts using identical URLs and `curl -w` fields:

```text
time_connect time_appconnect time_starttransfer time_total
```

Then run at least three identical minimal model requests with:

- The same Codex version.
- The same model.
- `model_reasoning_effort=none`.
- The same prompt.
- The same MCP enablement.

If B is consistently about 30 seconds slower, inspect B-only MCP configuration. Temporarily disable one MCP with:

```bash
codex exec \
  -c mcp_servers.<name>.enabled=false \
  -c model_reasoning_effort='"none"' \
  --skip-git-repo-check \
  'Reply with exactly: PONG'
```

Remove or repair an MCP only after this control test confirms the cause.

## 8. Rollback

1. Stop and disable the A tunnel service.
2. Remove or rename B's wrapper so the original Codex path wins.
3. Restore B's backed-up auth only if it remains valid and the user wants it.
4. Restore any backed-up B configuration.
5. Leave `~/.codex/sessions` untouched.

The relay cannot operate when A, A's proxy, or the reverse SSH connection is offline.
