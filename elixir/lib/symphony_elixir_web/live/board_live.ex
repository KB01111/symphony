defmodule SymphonyElixirWeb.BoardLive do
  @moduledoc """
  Tracker-backed kanban board.

  Columns come from the configured active and terminal states. Issue cards are
  read-only and reflect the tracker plus the live orchestrator state.
  """

  use Phoenix.LiveView, layout: {SymphonyElixirWeb.Layouts, :app}

  alias SymphonyElixir.{Config, Orchestrator, ProviderCatalog, Tracker}

  @refresh_ms 20_000

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        active_page: :board,
        page_title: "Board · Symphony",
        tracker: nil,
        states: [],
        terminal_states: [],
        columns: [],
        issues: [],
        running: MapSet.new(),
        blocked: MapSet.new(),
        loading: true,
        error: nil,
        filter: "",
        last_refreshed: nil,
        task_ref: nil
      )

    if connected?(socket) do
      send(self(), :refresh)
      schedule_refresh()
    end

    {:ok, socket}
  end

  @impl true
  def handle_event("refresh", _params, socket) do
    if socket.assigns.loading do
      {:noreply, socket}
    else
      {:noreply, start_refresh(socket)}
    end
  end

  def handle_event("filter", %{"filter" => filter}, socket) do
    {:noreply, assign_filtered(socket, filter)}
  end

  def handle_event("clear_filter", _params, socket) do
    {:noreply, assign_filtered(socket, "")}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, start_refresh(socket)}

  def handle_info(:refresh_tick, socket) do
    schedule_refresh()

    if socket.assigns.loading do
      {:noreply, socket}
    else
      {:noreply, start_refresh(socket)}
    end
  end

  def handle_info({ref, result}, socket) when is_reference(ref) do
    if ref == socket.assigns.task_ref do
      Process.demonitor(ref, [:flush])
      {:noreply, apply_result(socket, result)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, socket) do
    if ref == socket.assigns.task_ref do
      {:noreply,
       assign(socket,
         loading: false,
         task_ref: nil,
         error: "Board refresh failed: " <> format_reason(reason)
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <section class="page-shell board-page">
      <header class="page-header">
        <div>
          <p class="eyebrow">Kanban</p>
          <h1 class="page-title">Work board</h1>
          <p class="page-subtitle">
            Live issue columns from
            <strong><%= tracker_label(@tracker) %></strong>.
            Running and blocked agent sessions are marked on their cards.
          </p>
        </div>

        <div class="page-actions">
          <button type="button" class="secondary" phx-click="refresh" disabled={@loading}>
            <%= if @loading, do: "Refreshing…", else: "Refresh" %>
          </button>
          <a class="button-link" href="/settings">Provider settings</a>
        </div>
      </header>

      <div :if={@error} class="notice notice-error">
        <%= @error %>
      </div>

      <form class="board-toolbar" phx-change="filter" phx-submit="filter">
        <input
          class="input board-filter"
          type="search"
          name="filter"
          value={@filter}
          placeholder="Filter by ID, title, label, or assignee"
          autocomplete="off"
        />
        <button
          :if={@filter != ""}
          type="button"
          class="subtle-button"
          phx-click="clear_filter"
        >
          Clear
        </button>
        <span class="board-meta">
          <%= if @last_refreshed do %>
            Updated <%= format_time(@last_refreshed) %>
          <% else %>
            Loading issues…
          <% end %>
        </span>
      </form>

      <div :if={@columns == []} class="empty-card">
        <h2>No columns configured</h2>
        <p>
          Add active and terminal states in <a class="auth-link" href="/settings">Provider settings</a>
          to build the board.
        </p>
      </div>

      <div :if={@columns != []} class="board-scroll">
        <section
          :for={column <- @columns}
          class={"board-column" <> if(column.terminal, do: " board-column-terminal", else: "")}
        >
          <header class="board-column-header">
            <span class="board-column-name"><%= column.name %></span>
            <span class="board-count"><%= column.count %></span>
          </header>

          <div class="board-cards">
            <p :if={column.cards == []} class="board-empty">No issues</p>

            <article
              :for={card <- column.cards}
              class={
                "board-card" <>
                  if(card.running, do: " board-card-running", else: "") <>
                  if(card.blocked, do: " board-card-blocked", else: "")
              }
            >
              <div class="board-card-top">
                <span class="issue-id"><%= card.issue.identifier || "—" %></span>
                <span :if={card.running} class="card-badge card-badge-live">Running</span>
                <span :if={card.blocked} class="card-badge card-badge-blocked">Blocked</span>
              </div>

              <%= if card.issue.url do %>
                <a
                  class="board-card-title"
                  href={card.issue.url}
                  target="_blank"
                  rel="noopener noreferrer"
                ><%= card.issue.title || "(untitled)" %></a>
              <% else %>
                <span class="board-card-title"><%= card.issue.title || "(untitled)" %></span>
              <% end %>

              <div class="board-card-meta">
                <span :if={card.issue.assignee_id} class="muted">
                  @<%= card.issue.assignee_id %>
                </span>
                <span
                  :if={priority_label(card.issue.priority)}
                  class={"priority-chip priority-#{card.issue.priority}"}
                >
                  <%= priority_label(card.issue.priority) %>
                </span>
              </div>

              <div :if={card.issue.labels != []} class="label-row">
                <span
                  :for={label <- Enum.take(card.issue.labels, 3)}
                  class="label-chip"
                ><%= label %></span>
                <span :if={length(card.issue.labels) > 3} class="label-chip">
                  +<%= length(card.issue.labels) - 3 %>
                </span>
              </div>
            </article>
          </div>
        </section>
      </div>
    </section>
    """
  end

  defp assign_filtered(socket, filter) do
    columns =
      build_columns(
        socket.assigns.states,
        socket.assigns.terminal_states,
        socket.assigns.issues,
        socket.assigns.running,
        socket.assigns.blocked,
        filter
      )

    assign(socket, filter: filter, columns: columns)
  end

  defp start_refresh(socket) do
    case Config.settings() do
      {:ok, settings} ->
        tracker = settings.tracker
        states = normalize_states(tracker.active_states)
        terminal_states = normalize_states(tracker.terminal_states)

        task =
          Task.Supervisor.async_nolink(SymphonyElixir.TaskSupervisor, fn ->
            result = safe_fetch(states ++ terminal_states)
            snapshot = Orchestrator.snapshot(Orchestrator, 2_000)
            {result, snapshot}
          end)

        assign(socket,
          tracker: tracker,
          states: states,
          terminal_states: terminal_states,
          loading: true,
          error: nil,
          task_ref: task.ref
        )

      {:error, reason} ->
        assign(socket,
          loading: false,
          task_ref: nil,
          error: "Tracker configuration is invalid: " <> format_reason(reason)
        )
    end
  end

  defp safe_fetch(states) do
    try do
      Tracker.fetch_issues_by_states(states)
    rescue
      exception -> {:error, Exception.message(exception)}
    catch
      kind, reason -> {:error, {kind, reason}}
    end
  end

  defp apply_result(socket, {result, snapshot}) do
    running = identifier_set(snapshot, :running)
    blocked = identifier_set(snapshot, :blocked)

    case result do
      {:ok, issues} ->
        columns =
          build_columns(
            socket.assigns.states,
            socket.assigns.terminal_states,
            issues,
            running,
            blocked,
            socket.assigns.filter
          )

        assign(socket,
          issues: issues,
          running: running,
          blocked: blocked,
          columns: columns,
          loading: false,
          error: nil,
          last_refreshed: DateTime.utc_now(),
          task_ref: nil
        )

      {:error, reason} ->
        columns =
          build_columns(
            socket.assigns.states,
            socket.assigns.terminal_states,
            [],
            running,
            blocked,
            socket.assigns.filter
          )

        assign(socket,
          running: running,
          blocked: blocked,
          columns: columns,
          loading: false,
          task_ref: nil,
          error: "Tracker request failed: " <> format_reason(reason)
        )
    end
  end

  defp build_columns(states, terminal_states, issues, running, blocked, filter) do
    configured =
      Enum.map(states, &{&1, false}) ++ Enum.map(terminal_states, &{&1, true})

    groups = Enum.group_by(issues, &normalize_state(&1.state))

    extra =
      groups
      |> Map.keys()
      |> Enum.reject(fn state ->
        Enum.any?(configured, fn {name, _terminal} -> normalize_state(name) == state end)
      end)
      |> Enum.sort()

    columns =
      configured
      |> Kernel.++(Enum.map(extra, &{&1, false}))
      |> Enum.uniq_by(fn {name, _terminal} -> normalize_state(name) end)

    Enum.map(columns, fn {name, terminal?} ->
      cards =
        groups
        |> Map.get(normalize_state(name), [])
        |> Enum.filter(&matches_filter?(&1, filter))
        |> Enum.sort_by(&issue_sort_key/1)
        |> Enum.map(fn issue ->
          %{
            issue: issue,
            running: MapSet.member?(running, issue.identifier),
            blocked: MapSet.member?(blocked, issue.identifier)
          }
        end)

      %{name: display_state(name), terminal: terminal?, cards: cards, count: length(cards)}
    end)
  end

  defp normalize_states(states) when is_list(states) do
    states
    |> Enum.map(&to_string/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp normalize_states(_states), do: []

  defp normalize_state(state) when is_binary(state) do
    state |> String.trim() |> String.downcase()
  end

  defp normalize_state(_state), do: "unknown"

  defp display_state(state) when is_binary(state) and state != "", do: state
  defp display_state(_state), do: "Unknown"

  defp identifier_set(snapshot, key) when is_map(snapshot) do
    snapshot
    |> Map.get(key, [])
    |> Enum.map(& &1.identifier)
    |> Enum.reject(&is_nil/1)
    |> MapSet.new()
  end

  defp identifier_set(_snapshot, _key), do: MapSet.new()

  defp matches_filter?(_issue, filter) when filter in [nil, ""], do: true

  defp matches_filter?(issue, filter) do
    haystack =
      [issue.identifier, issue.title, issue.state, issue.assignee_id | List.wrap(issue.labels)]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")
      |> String.downcase()

    String.contains?(haystack, String.downcase(filter))
  end

  defp issue_sort_key(issue), do: {issue.priority || 99, String.downcase(issue.identifier || "")}

  defp priority_label(1), do: "Urgent"
  defp priority_label(2), do: "High"
  defp priority_label(3), do: "Medium"
  defp priority_label(4), do: "Low"
  defp priority_label(_priority), do: nil

  defp tracker_label(nil), do: "no tracker"

  defp tracker_label(tracker) do
    label = ProviderCatalog.label(tracker.kind)

    case ProviderCatalog.scope_label(tracker) do
      nil -> label
      scope -> "#{label} · #{scope}"
    end
  end

  defp format_time(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%H:%M:%S UTC")
  end

  defp format_time(_datetime), do: ""

  defp format_reason({:linear_api_status, status}) do
    "Linear API returned HTTP #{status}. Check the API key and project slug."
  end

  defp format_reason({:linear_graphql_errors, _errors}) do
    "Linear rejected the GraphQL request. Check the API key and project slug."
  end

  defp format_reason(reason) do
    reason
    |> inspect(limit: 12, printable_limit: 280)
    |> String.replace(~r/(lin_api_|sk-|ghp_|glpat-)[A-Za-z0-9_-]+/, "\\1[redacted]")
  end

  defp schedule_refresh do
    Process.send_after(self(), :refresh_tick, @refresh_ms)
  end
end
