---
tracker:
  kind: memory
polling:
  interval_ms: 30000
workspace:
  root: /data/workspaces
hooks: {}
agent:
  max_concurrent_agents: 2
  max_turns: 20
codex:
  command: codex app-server
  approval_policy: never
  thread_sandbox: workspace-write
  turn_sandbox_policy:
    type: workspaceWrite
    networkAccess: true
server:
  host: "0.0.0.0"
  port: 4000
observability:
  dashboard_enabled: true
---

You are working on an issue from the configured tracker.

Identifier: {{ issue.identifier }}
Title: {{ issue.title }}

Body:
{% if issue.description %}
{{ issue.description }}
{% else %}
No description provided.
{% endif %}

Work only in the provided workspace. Report completed actions and blockers.
