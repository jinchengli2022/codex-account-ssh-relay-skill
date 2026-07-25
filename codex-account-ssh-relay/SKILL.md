---
name: codex-account-ssh-relay
description: Set up, validate, benchmark, or repair a two-host Codex CLI relay where host A can access OpenAI and is already signed in with ChatGPT, while SSH host B cannot reach OpenAI and must run Codex without a second interactive login. Use for reverse SSH proxy tunnels, careful Codex auth-file migration, per-command proxy wrappers, persistent user services, latency diagnosis, MCP timeout diagnosis, and rollback of this topology.
---

# Codex Account SSH Relay

Implement this topology:

```text
B Codex CLI -> B loopback port -> reverse SSH tunnel -> A loopback HTTP proxy -> OpenAI
```

Keep Codex execution and project files on B. Use A only as the authenticated credential source and network egress.

## Safety rules

- Confirm the user controls both hosts and organizational policy permits sending B's code to OpenAI through A.
- Never print, inspect, commit, or log `auth.json` contents.
- Never commit real IPs, usernames, tokens, SSH keys, cookies, or proxy credentials.
- Bind every relay listener to `127.0.0.1`; never expose it publicly.
- Do not change A's existing proxy or global proxy variables. Route only the reverse tunnel and B's Codex wrapper.
- Treat credential copying as sensitive, host-local session deployment. Prefer official device authentication or Enterprise access tokens when the user permits them.
- Back up B's existing auth and configuration before replacement. Preserve `~/.codex/sessions`.
- Do not mistake `codex login status` for server-side validity; finish with a real minimal model call.

## Workflow

1. Read [references/runbook.md](references/runbook.md) completely.
2. Collect parameters: A proxy address, B SSH destination and port, unused B loopback relay port, A/B Codex paths, and persistence requirements.
3. Run read-only preflight checks on both hosts. Use `scripts/diagnose-relay.sh` when suitable.
4. Establish a temporary reverse SSH tunnel and verify B can reach both `api.openai.com` and `chatgpt.com` through it.
5. Check B's existing auth with a real model request.
6. Only if B returns an invalidated/absent-token error and the user explicitly wants no second login:
   - Back up B's `auth.json`.
   - Transfer A's file over SSH without displaying it.
   - Set directory mode `700` and file mode `600`.
7. Create a B-side wrapper earlier in interactive `PATH` than the installed Codex. Set proxy variables only in that wrapper and execute the real Codex binary by absolute path.
8. Make the A-side tunnel persistent with a narrowly scoped user service. Report whether linger is enabled; do not assume boot persistence when it is not.
9. Validate version, active path, auth file permissions, session count, network path, tunnel restart count, and a real `codex exec` response.
10. Benchmark A and B with identical version, model, reasoning effort, prompt, and MCP state.

## Diagnosis priorities

When B becomes unusable, check in this order:

1. A proxy listener and A internet access.
2. A tunnel service state and restart count.
3. B relay port listener and HTTP/TLS request timings.
4. B wrapper resolution in an interactive shell.
5. Server-side auth validity with a real request.
6. Codex version parity.
7. B-only MCP servers, especially `npx ...@latest`, unreachable loopback endpoints, and fixed 30-second startup/shutdown delays.
8. Default reasoning effort differences.

Do not “fix” an auth failure by repeatedly copying credentials before confirming the tunnel works. Do not attribute a stable 30-second delay to SSH latency when a disabled-MCP control test removes it.

## Handoff

Report:

- Files and services created or changed.
- Backup paths.
- Whether A must remain logged in.
- Whether B history remained intact.
- Exact verification result and measured latency.
- How to stop, restart, disable, and roll back the relay.
- Any temporary archives or sensitive copies that remain.
