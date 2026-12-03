defmodule SymphonyElixirWeb.SettingsLive do
  @moduledoc """
  Provider and runtime settings for Symphony.

  Provider profiles are stored outside the repository, merged over the
  `WORKFLOW.md` front matter, and reloaded live. Secrets are never rendered
  back into the page.
  """

  use Phoenix.LiveView, layout: {SymphonyElixirWeb.Layouts, :app}

  alias SymphonyElixir.{Config, ProviderCatalog, Settings, Tracker}

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(active_page: :settings, page_title: "Settings · Symphony")
      |> assign(load_form())
      |> assign(notice: nil, error: nil, connection: nil, testing: false, test_ref: nil)

    {:ok, socket}
  end

  @impl true
  def handle_event("select_provider", %{"kind" => kind}, socket) do
    catalog = ProviderCatalog.get(kind)

    profiles =
      Map.put(socket.assigns.profiles, socket.assigns.kind, socket.assigns.provider)

    provider = Map.get(profiles, catalog.id, %{})

    {:noreply,
     assign(socket,
       kind: catalog.id,
       catalog: catalog,
       provider: provider,
       profiles: profiles,
       active_states: join_list(catalog.default_active_states),
       terminal_states: join_list(catalog.default_terminal_states),
       notice: nil,
       error: nil,
       connection: nil
     )}
  end

  def handle_event("save", params, socket) do
    tracker_params = Map.get(params, "tracker", %{})
    agent_params = Map.get(params, "agent", %{})
    codex_params = Map.get(params, "codex", %{})

    kind = Map.get(tracker_params, "kind") || socket.assigns.kind
    catalog = ProviderCatalog.get(kind)

    provider =
      merge_provider_params(
        socket.assigns.provider,
        Map.get(tracker_params, "provider", %{}),
        catalog.fields
      )

    active_states =
      case split_list(Map.get(tracker_params, "active_states")) do
        [] -> catalog.default_active_states
        states -> states
      end

    terminal_states =
      case split_list(Map.get(tracker_params, "terminal_states")) do
        [] -> catalog.default_terminal_states
        states -> states
      end

    labels = split_list(Map.get(tracker_params, "required_labels"))
    max_agents_default = parse_int_or(socket.assigns.max_concurrent_agents, 2)
    max_turns_default = parse_int_or(socket.assigns.max_turns, 20)

    with {:ok, max_agents} <-
           parse_positive_int(Map.get(agent_params, "max_concurrent_agents"), max_agents_default),
         {:ok, max_turns} <-
           parse_positive_int(Map.get(agent_params, "max_turns"), max_turns_default) do
      codex_command = String.trim(Map.get(codex_params, "command") || "")

      overrides = %{
        "tracker" => %{
          "kind" => catalog.id,
          "provider" => provider,
          "active_states" => active_states,
          "terminal_states" => terminal_states,
          "required_labels" => labels,
          "api_key" => nil,
          "project_slug" => nil,
          "assignee" => nil,
          "endpoint" => nil
        },
        "agent" => %{
          "max_concurrent_agents" => max_agents,
          "max_turns" => max_turns
        }
      }

      overrides =
        if codex_command == "" do
          overrides
        else
          Map.put(overrides, "codex", %{"command" => codex_command})
        end

      profiles = Map.put(socket.assigns.profiles, catalog.id, provider)

      case Settings.save(overrides, profiles) do
        :ok ->
          socket =
            socket
            |> assign(load_form())
            |> assign(
              notice: "Provider settings saved and applied. The runtime reloaded.",
              error: nil
            )

          {:noreply, begin_test(socket)}

        {:error, reason} ->
          {:noreply,
           assign(socket,
             error: "Could not save settings: " <> format_save_error(reason),
             notice: nil
           )}
      end
    else
      {:error, :invalid_number} ->
        {:noreply,
         assign(socket,
           error: "Agent limits must be positive whole numbers.",
           notice: nil
         )}
    end
  end

  def handle_event("test", _params, socket), do: {:noreply, begin_test(socket)}

  def handle_event("reset", _params, socket) do
    case Settings.clear() do
      :ok ->
        socket =
          socket
          |> assign(load_form())
          |> assign(
            notice: "Saved overrides removed. WORKFLOW.md is active again.",
            error: nil
          )

        {:noreply, begin_test(socket)}

      {:error, reason} ->
        {:noreply,
         assign(socket,
           error: "Could not clear settings: " <> format_save_error(reason),
           notice: nil
         )}
    end
  end

  @impl true
  def handle_info({ref, result}, socket) when is_reference(ref) do
    if ref == socket.assigns.test_ref do
      Process.demonitor(ref, [:flush])

      connection =
        case result do
          {:ok, issues} ->
            %{status: :ok, count: length(issues), at: DateTime.utc_now()}

          {:error, reason} ->
            %{status: :error, message: "Connection failed: " <> format_save_error(reason)}
        end

      {:noreply, assign(socket, testing: false, test_ref: nil, connection: connection)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, socket) do
    if ref == socket.assigns.test_ref do
      {:noreply,
       assign(socket,
         testing: false,
         test_ref: nil,
         connection: %{
           status: :error,
           message: "Connection test failed: " <> format_reason(reason)
         }
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <section class="page-shell settings-page">
      <header class="page-header">
        <div>
          <p class="eyebrow">Configuration</p>
          <h1 class="page-title">Provider settings</h1>
          <p class="page-subtitle">
            Connect a tracker, choose the states that become board columns, and tune the
            Codex runtime. Overrides are stored outside the repository and merged over
            <code>WORKFLOW.md</code>.
          </p>
        </div>

        <div class="page-actions">
          <span class="provider-pill">
            <span class="provider-dot"></span>
            Active: <strong><%= ProviderCatalog.label(@saved_kind) %></strong>
          </span>
          <a class="button-link button-link-secondary" href="/board">Open board</a>
        </div>
      </header>

      <div :if={@notice} class="notice"><%= @notice %></div>
      <div :if={@error} class="notice notice-error"><%= @error %></div>

      <div class="settings-grid">
        <aside class="provider-picker" aria-label="Providers">
          <button
            :for={provider <- @providers}
            type="button"
            class={"provider-tab" <> if(provider.id == @kind, do: " provider-tab-active", else: "")}
            phx-click="select_provider"
            phx-value-kind={provider.id}
          >
            <span class="provider-name"><%= provider.name %></span>
            <span class="provider-desc"><%= provider.description %></span>
            <span class="provider-tab-state">
              <%= provider_state(provider.id, @kind, @saved_kind, @profiles) %>
            </span>
          </button>
        </aside>

        <form class="settings-card" phx-submit="save">
          <input type="hidden" name="tracker[kind]" value={@kind} />

          <header class="settings-card-header">
            <h2><%= @catalog.name %> connection</h2>
            <p><%= @catalog.description %></p>
          </header>

          <div :if={@catalog.fields == []} class="notice">
            The in-memory tracker keeps the dashboard and board usable without credentials,
            but it never dispatches work.
          </div>

          <div :if={@catalog.fields != []} class="form-grid">
            <%= for field <- @catalog.fields do %>
              <.provider_field
                field={field}
                value={field_value(@provider, field)}
                hint={field_hint(@provider, field)}
              />
            <% end %>
          </div>

          <header class="settings-card-header">
            <h2>Board states</h2>
            <p>These states become kanban columns and define what the orchestrator polls.</p>
          </header>

          <div class="form-grid">
            <label class="field">
              <span class="field-label">Active states</span>
              <textarea
                class="input textarea"
                name="tracker[active_states]"
                rows="3"
                spellcheck="false"
              ><%= @active_states %></textarea>
              <span class="field-help">Comma or newline separated.</span>
            </label>

            <label class="field">
              <span class="field-label">Terminal states</span>
              <textarea
                class="input textarea"
                name="tracker[terminal_states]"
                rows="3"
                spellcheck="false"
              ><%= @terminal_states %></textarea>
              <span class="field-help">Completed or cancelled states.</span>
            </label>
          </div>

          <label class="field">
            <span class="field-label">Required labels</span>
            <input
              class="input"
              type="text"
              name="tracker[required_labels]"
              value={@required_labels}
              placeholder="Optional, comma separated"
              autocomplete="off"
              spellcheck="false"
            />
            <span class="field-help">Issues must carry every label to be dispatched.</span>
          </label>

          <header class="settings-card-header">
            <h2>Agent runtime</h2>
            <p>Applied the next time the orchestrator polls.</p>
          </header>

          <div class="form-grid">
            <label class="field">
              <span class="field-label">Max concurrent agents</span>
              <input
                class="input"
                type="number"
                min="1"
                name="agent[max_concurrent_agents]"
                value={@max_concurrent_agents}
              />
            </label>

            <label class="field">
              <span class="field-label">Max turns per issue</span>
              <input
                class="input"
                type="number"
                min="1"
                name="agent[max_turns]"
                value={@max_turns}
              />
            </label>
          </div>

          <label class="field">
            <span class="field-label">Codex command</span>
            <input
              class="input"
              type="text"
              name="codex[command]"
              value={@codex_command}
              spellcheck="false"
            />
            <span class="field-help">The app-server command Symphony launches in each workspace.</span>
          </label>

          <div class="form-actions">
            <button type="submit">Save &amp; reload</button>
            <button type="button" class="secondary" phx-click="test" disabled={@testing}>
              <%= if @testing, do: "Testing…", else: "Test saved connection" %>
            </button>
            <button
              type="button"
              class="secondary"
              phx-click="reset"
              data-confirm="Remove all saved UI overrides and use WORKFLOW.md again?"
            >
              Restore WORKFLOW.md
            </button>
          </div>

          <div
            :if={@connection}
            class={"notice" <> if(@connection.status == :error, do: " notice-error", else: "")}
          >
            <%= if @connection.status == :ok do %>
              Connected. Found <strong><%= @connection.count %></strong> issue(s) at
              <%= format_time(@connection.at) %>.
            <% else %>
              <%= @connection.message %>
            <% end %>
          </div>
        </form>
      </div>
    </section>
    """
  end

  attr(:field, :map, required: true)
  attr(:value, :string, default: "")
  attr(:hint, :string, default: nil)

  defp provider_field(assigns) do
    ~H"""
    <label class="field">
      <span class="field-label"><%= @field.label %></span>
      <input
        class="input"
        type={if @field.type == :password, do: "password", else: "text"}
        name={"tracker[provider][#{@field.key}]"}
        value={@value}
        placeholder={@field.placeholder}
        autocomplete="off"
        spellcheck="false"
      />
      <span class="field-help">
        <%= @field.help %>
        <span :if={@hint} class="field-hint"><%= @hint %></span>
      </span>
    </label>
    """
  end

  defp load_form do
    config = Settings.effective_config()
    tracker = Map.get(config, "tracker", %{}) || %{}
    saved_kind = Map.get(tracker, "kind") || "memory"
    saved_provider = provider_from_config(tracker, saved_kind)
    profiles = Settings.profiles()
    provider = Map.get(profiles, saved_kind, saved_provider)
    catalog = ProviderCatalog.get(saved_kind)

    active_states = list_or_default(tracker["active_states"], catalog.default_active_states)
    terminal_states = list_or_default(tracker["terminal_states"], catalog.default_terminal_states)
    labels = list_or_default(tracker["required_labels"], [])

    agent = Map.get(config, "agent", %{}) || %{}
    codex = Map.get(config, "codex", %{}) || %{}

    %{
      saved_kind: saved_kind,
      kind: saved_kind,
      catalog: catalog,
      provider: provider,
      profiles: profiles,
      providers: ProviderCatalog.all(),
      active_states: join_list(active_states),
      terminal_states: join_list(terminal_states),
      required_labels: join_list(labels),
      max_concurrent_agents: to_string(agent["max_concurrent_agents"] || 2),
      max_turns: to_string(agent["max_turns"] || 20),
      codex_command: codex["command"] || "codex app-server"
    }
  end

  defp provider_from_config(tracker, "linear") do
    provider = tracker["provider"] |> stringify()

    legacy = %{
      "api_key" => tracker["api_key"],
      "project_slug" => tracker["project_slug"],
      "assignee" => tracker["assignee"],
      "endpoint" => tracker["endpoint"]
    }

    legacy
    |> Map.merge(provider)
    |> compact()
  end

  defp provider_from_config(tracker, _kind) do
    tracker["provider"]
    |> stringify()
    |> compact()
  end

  defp stringify(value) when is_map(value) do
    Map.new(value, fn {key, item} -> {to_string(key), to_string(item)} end)
  end

  defp stringify(_value), do: %{}

  defp compact(map) do
    map
    |> Enum.reject(fn {_key, value} ->
      not is_binary(value) or String.trim(value) == ""
    end)
    |> Map.new()
  end

  defp merge_provider_params(existing, params, fields) when is_map(params) do
    Enum.reduce(fields, existing, fn field, acc ->
      value =
        case Map.get(params, field.key) do
          nil -> ""
          raw -> raw |> to_string() |> String.trim()
        end

      cond do
        field.type == :password and value == "" -> acc
        value == "" -> Map.delete(acc, field.key)
        true -> Map.put(acc, field.key, value)
      end
    end)
  end

  defp merge_provider_params(existing, _params, _fields), do: existing

  defp field_value(_provider, %{type: :password}), do: ""

  defp field_value(provider, field) do
    case Map.get(provider, field.key) do
      nil -> ""
      value -> to_string(value)
    end
  end

  defp field_hint(provider, %{type: :password} = field) do
    case Map.get(provider, field.key) do
      nil -> nil
      "" -> nil
      "$" <> _ = reference -> "Currently using #{reference}"
      _value -> "A value is already configured"
    end
  end

  defp field_hint(_provider, _field), do: nil

  defp provider_state(id, kind, saved_kind, profiles) do
    cond do
      id == kind and id == saved_kind -> "Active"
      id == kind -> "Selected"
      configured_profile?(profiles, id) -> "Configured"
      true -> "Not configured"
    end
  end

  defp configured_profile?(profiles, id) do
    profiles
    |> Map.get(id, %{})
    |> Enum.any?(fn {_key, value} -> is_binary(value) and String.trim(value) != "" end)
  end

  defp begin_test(socket) do
    case Config.settings() do
      {:ok, settings} ->
        states = settings.tracker.active_states || []

        task =
          Task.Supervisor.async_nolink(SymphonyElixir.TaskSupervisor, fn ->
            try do
              Tracker.fetch_issues_by_states(states)
            rescue
              exception -> {:error, Exception.message(exception)}
            end
          end)

        assign(socket, testing: true, connection: nil, test_ref: task.ref)

      {:error, reason} ->
        assign(socket,
          testing: false,
          test_ref: nil,
          error: "Cannot test the saved connection: " <> format_save_error(reason)
        )
    end
  end

  defp parse_int_or(value, fallback) do
    case Integer.parse(to_string(value || "")) do
      {integer, ""} -> integer
      _ -> fallback
    end
  end

  defp parse_positive_int(value, fallback) when is_binary(value) do
    case String.trim(value) do
      "" ->
        {:ok, fallback}

      trimmed ->
        case Integer.parse(trimmed) do
          {integer, ""} when integer > 0 -> {:ok, integer}
          _ -> {:error, :invalid_number}
        end
    end
  end

  defp parse_positive_int(_value, fallback), do: {:ok, fallback}

  defp split_list(value) when is_list(value) do
    value
    |> Enum.map(&to_string/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp split_list(value) when is_binary(value) do
    value
    |> String.split(~r/[\n,]/, trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp split_list(_value), do: []

  defp list_or_default(value, default) when is_list(value) do
    case split_list(value) do
      [] -> default
      list -> list
    end
  end

  defp list_or_default(_value, default), do: default

  defp join_list(list) when is_list(list) do
    list
    |> Enum.map(&to_string/1)
    |> Enum.join(", ")
  end

  defp join_list(_list), do: ""

  defp format_time(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%H:%M:%S UTC")
  end

  defp format_time(_datetime), do: ""

  defp format_save_error(:missing_linear_api_token), do: "A Linear API key is required."
  defp format_save_error(:missing_linear_project_slug), do: "A Linear project slug is required."
  defp format_save_error(:invalid_linear_endpoint), do: "The Linear endpoint is invalid."

  defp format_save_error(:missing_github_token), do: "A GitHub token is required."
  defp format_save_error(:missing_github_repo), do: "A GitHub repository (owner/repo) is required."
  defp format_save_error(:invalid_github_repo), do: "The GitHub repository must be in owner/repo form."
  defp format_save_error(:invalid_github_api_url), do: "The GitHub API URL is invalid."
  defp format_save_error(:invalid_github_states), do: "GitHub only supports the states open and closed."

  defp format_save_error(:missing_gitlab_api_key), do: "A GitLab token is required."
  defp format_save_error(:missing_gitlab_project_path), do: "A GitLab project path is required."
  defp format_save_error(:invalid_gitlab_project_path), do: "The GitLab project path must be group/project."
  defp format_save_error(:invalid_gitlab_api_url), do: "The GitLab API URL is invalid."
  defp format_save_error(:invalid_gitlab_states), do: "GitLab only supports the states opened and closed."

  defp format_save_error(:missing_jira_base_url), do: "A Jira base URL is required."
  defp format_save_error(:invalid_jira_base_url), do: "The Jira base URL is invalid."
  defp format_save_error(:missing_jira_email), do: "A Jira account email is required."
  defp format_save_error(:missing_jira_api_token), do: "A Jira API token is required."
  defp format_save_error(:missing_jira_project_key), do: "A Jira project key is required."
  defp format_save_error(:invalid_jira_states), do: "Jira states must not be blank."

  defp format_save_error(:missing_asana_api_key), do: "An Asana personal access token is required."
  defp format_save_error(:missing_asana_project_gid), do: "An Asana project GID is required."
  defp format_save_error(:invalid_asana_endpoint), do: "The Asana endpoint is invalid."
  defp format_save_error(:invalid_asana_states), do: "Asana states must not be blank."

  defp format_save_error({:invalid_workflow_config, message}) when is_binary(message), do: message

  defp format_save_error(reason), do: format_reason(reason)

  defp format_reason(reason) do
    reason
    |> inspect(limit: 12, printable_limit: 280)
    |> String.replace(~r/(lin_api_|sk-|ghp_|glpat-)[A-Za-z0-9_-]+/, "\\1[redacted]")
  end
end
