defmodule SymphonyElixir.ProviderCatalog do
  @moduledoc """
  Supported tracker providers and their settings fields.
  """

  @providers [
    %{
      id: "linear",
      name: "Linear",
      description: "Linear projects, issues, and workflow states.",
      fields: [
        %{
          key: "api_key",
          label: "API key",
          type: :password,
          placeholder: "lin_api_… or $LINEAR_API_KEY",
          help: "Personal API key from Linear → Settings → Security & access."
        },
        %{
          key: "project_slug",
          label: "Project slug",
          type: :text,
          placeholder: "symphony-0c79b11b75ea",
          help: "The slug from the Linear project URL."
        },
        %{
          key: "assignee",
          label: "Assignee filter",
          type: :text,
          placeholder: "Optional user ID",
          help: "Only dispatch issues assigned to this Linear user."
        },
        %{
          key: "endpoint",
          label: "GraphQL endpoint",
          type: :text,
          placeholder: "https://api.linear.app/graphql",
          help: "Optional override for self-hosted or proxy setups."
        }
      ],
      default_active_states: ["Todo", "In Progress", "Merging", "Rework"],
      default_terminal_states: ["Human Review", "Closed", "Cancelled", "Canceled", "Duplicate", "Done"]
    },
    %{
      id: "github",
      name: "GitHub Issues",
      description: "Repository issues from GitHub or GitHub Enterprise.",
      fields: [
        %{
          key: "token",
          label: "Access token",
          type: :password,
          placeholder: "ghp_… or $GITHUB_TOKEN",
          help: "Token with repository issue read access."
        },
        %{
          key: "repo",
          label: "Repository",
          type: :text,
          placeholder: "owner/repo",
          help: "The repository whose issues Symphony should poll."
        },
        %{
          key: "api_url",
          label: "API URL",
          type: :text,
          placeholder: "https://api.github.com",
          help: "Optional GitHub Enterprise API URL."
        }
      ],
      default_active_states: ["open"],
      default_terminal_states: ["closed"]
    },
    %{
      id: "jira",
      name: "Jira Cloud",
      description: "Jira Cloud project issues and workflow statuses.",
      fields: [
        %{
          key: "base_url",
          label: "Base URL",
          type: :text,
          placeholder: "https://your-domain.atlassian.net",
          help: "Your Jira Cloud site URL."
        },
        %{
          key: "email",
          label: "Account email",
          type: :text,
          placeholder: "you@example.com",
          help: "Email for the Jira API token."
        },
        %{
          key: "api_token",
          label: "API token",
          type: :password,
          placeholder: "Jira API token",
          help: "Create one at id.atlassian.com → Security → API tokens."
        },
        %{
          key: "project_key",
          label: "Project key",
          type: :text,
          placeholder: "SYM",
          help: "The project key used in issue identifiers."
        }
      ],
      default_active_states: ["To Do", "In Progress"],
      default_terminal_states: ["Done", "Closed", "Cancelled"]
    },
    %{
      id: "asana",
      name: "Asana",
      description: "Asana project tasks and sections.",
      fields: [
        %{
          key: "api_key",
          label: "Personal access token",
          type: :password,
          placeholder: "Asana PAT or $ASANA_PAT",
          help: "Create a personal access token in Asana developer console."
        },
        %{
          key: "project_gid",
          label: "Project GID",
          type: :text,
          placeholder: "1200000000000000",
          help: "The numeric project GID from the Asana project URL."
        },
        %{
          key: "endpoint",
          label: "API endpoint",
          type: :text,
          placeholder: "https://app.asana.com/api/1.0",
          help: "Optional override for a proxy or mock server."
        }
      ],
      default_active_states: ["To Do", "In Progress"],
      default_terminal_states: ["Done", "Completed", "Cancelled"]
    },
    %{
      id: "gitlab",
      name: "GitLab Issues",
      description: "Project issues from GitLab.com or self-hosted GitLab.",
      fields: [
        %{
          key: "api_key",
          label: "Access token",
          type: :password,
          placeholder: "glpat-… or $GITLAB_PAT",
          help: "Token with api or read_api scope."
        },
        %{
          key: "project_path",
          label: "Project path",
          type: :text,
          placeholder: "group/project",
          help: "The full path of the GitLab project."
        },
        %{
          key: "api_url",
          label: "API URL",
          type: :text,
          placeholder: "https://gitlab.com/api/v4",
          help: "Optional self-hosted GitLab API URL."
        }
      ],
      default_active_states: ["opened"],
      default_terminal_states: ["closed"]
    },
    %{
      id: "memory",
      name: "In-memory",
      description: "Preview the dashboard without a live tracker.",
      fields: [],
      default_active_states: ["Todo", "In Progress"],
      default_terminal_states: ["Done", "Cancelled"]
    }
  ]

  @spec all() :: [map()]
  def all, do: @providers

  @spec get(String.t() | atom() | nil) :: map()
  def get(id) when is_atom(id), do: get(Atom.to_string(id))

  def get(id) do
    case Enum.find(@providers, &(&1.id == id)) do
      nil -> Enum.find(@providers, &(&1.id == "memory"))
      provider -> provider
    end
  end

  @spec label(String.t() | atom() | nil) :: String.t()
  def label(id), do: get(id).name

  @spec default_active_states(String.t() | atom() | nil) :: [String.t()]
  def default_active_states(id), do: get(id).default_active_states

  @spec default_terminal_states(String.t() | atom() | nil) :: [String.t()]
  def default_terminal_states(id), do: get(id).default_terminal_states

  @doc """
  Human-readable project/repository scope for the active tracker.
  """
  @spec scope_label(map() | nil) :: String.t() | nil
  def scope_label(nil), do: nil

  def scope_label(%{} = tracker) do
    kind = Map.get(tracker, :kind) || Map.get(tracker, "kind")
    provider = Map.get(tracker, :provider) || Map.get(tracker, "provider") || %{}

    value =
      case kind do
        "linear" ->
          Map.get(tracker, :project_slug) || Map.get(tracker, "project_slug") ||
            provider["project_slug"]

        "github" ->
          provider["repo"]

        "jira" ->
          provider["project_key"]

        "asana" ->
          provider["project_gid"]

        "gitlab" ->
          provider["project_path"]

        _ ->
          nil
      end

    if is_binary(value) and String.trim(value) != "", do: value, else: nil
  end

  def scope_label(_tracker), do: nil
end
