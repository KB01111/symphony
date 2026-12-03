# Symphony deployment

This fork adds Clerk OAuth, a provider settings UI, and a tracker-backed kanban board
to the Symphony observability dashboard. It packages the Elixir implementation as a
Docker image for Dokploy.

- Fork: <https://github.com/KB01111/symphony>
- Public URL: <https://symphony.kbhelios.dpdns.org>
- Dokploy project: `Symphony` → `production` → application `Symphony`

## UI

- `/` — live runtime dashboard with a provider badge and quick links.
- `/board` — kanban columns built from the tracker's active and terminal states.
  Cards are read-only, show labels/priority/assignee, and mark running or blocked
  agent sessions. The board refreshes every 20 seconds.
- `/settings` — connect Linear, GitHub Issues, Jira Cloud, Asana, GitLab, or the
  in-memory tracker. Provider profiles are retained when switching between providers.
  You can also edit the board states, required labels, agent concurrency, turn limit,
  and Codex command.

Settings are stored in `/data/settings.json` (mode `0600`) and merged over the
`WORKFLOW.md` front matter at load time. Secrets are never sent back to the browser:
password fields show only "already configured" or the `$ENV_VAR` reference they use.
Use **Restore WORKFLOW.md** to delete all UI overrides.

Mount a persistent volume at `/data` in Dokploy. Without a volume, the settings file,
workspaces, and logs are recreated when the container is replaced.

## Authentication

The dashboard and JSON API are protected by Clerk OAuth (OIDC authorization code flow
with PKCE). The OAuth application is registered in the Clerk instance
`rested-mullet-8371.clerk.accounts.dev` with the callback URL
`https://symphony.kbhelios.dpdns.org/auth/callback`.

Required environment variables:

| Variable | Purpose |
| --- | --- |
| `CLERK_ISSUER` | Clerk Frontend API origin, e.g. `https://rested-mullet-8371.clerk.accounts.dev` |
| `CLERK_CLIENT_ID` | OAuth application client ID |
| `CLERK_CLIENT_SECRET` | OAuth application client secret |
| `CLERK_REDIRECT_URI` | Must exactly match the registered callback URL |
| `SECRET_KEY_BASE` | Stable Phoenix session signing secret |
| `SYMPHONY_ALLOWED_EMAILS` | Optional comma-separated allowlist |
| `SYMPHONY_ALLOWED_EMAIL_DOMAINS` | Optional comma-separated email-domain allowlist |
| `SYMPHONY_API_TOKEN` | Optional bearer token for `/api/*` automation |
| `SYMPHONY_AUTH_DISABLED` | Set to `1` to bypass auth for local development only |

If neither allowlist is set, any user who can sign in to the Clerk instance can access
the dashboard. Set an allowlist for shared or production Clerk instances.

`/healthz` and the static assets are public so Traefik and container health checks work.

Signing out clears the Symphony session cookie. Clerk keeps its own browser session, so
signing in again may not prompt for credentials.

## Docker image

`Dockerfile` builds the Elixir escript with the `hexpm/elixir:1.19.5` image, then runs it
with Erlang/OTP, git, OpenSSH, and the pinned `@openai/codex` CLI in the runtime image.

The container runs as the unprivileged `symphony` user and stores logs/workspaces under
`/data`:

- `/data/log`
- `/data/workspaces`
- `/data/settings.json`

The default workflow at `deploy/WORKFLOW.md` uses the in-memory tracker, so the
dashboard runs without a tracker token but no agents are dispatched. To run real work,
either connect a provider in **Settings** or replace `deploy/WORKFLOW.md` with a workflow
for Linear/GitHub/Jira/Asana/GitLab and provide the matching credentials and Codex auth
(`OPENAI_API_KEY`, `CODEX_API_KEY`, or a mounted `~/.codex/auth.json`).

## Dokploy

- Source: public Git, `https://github.com/KB01111/symphony.git`, branch `main`
- Build: Dockerfile at the repository root
- Container port: `4000`
- Domain: `symphony.kbhelios.dpdns.org`, HTTPS with Let's Encrypt
- Health check: `GET /healthz`
