defmodule SymphonyElixir.Settings do
  @moduledoc """
  UI-managed overrides for provider and agent settings.

  Overrides are stored as JSON outside the repository and merged over the
  `WORKFLOW.md` front matter when the workflow is loaded. Secrets are written
  to the settings file with owner-only permissions and are never sent back to
  the browser.
  """

  use GenServer

  require Logger

  alias SymphonyElixir.{Config, Workflow, WorkflowStore}
  alias SymphonyElixir.Config.Schema

  @state_key {__MODULE__, :state}
  @filename "symphony_settings.json"

  @type overrides :: map()
  @type profiles :: %{optional(String.t()) => map()}

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @spec overrides() :: overrides()
  def overrides do
    state().overrides
  end

  @spec profiles() :: profiles()
  def profiles do
    state().profiles
  end

  @doc """
  Returns `WORKFLOW.md` front matter with the saved overrides applied.
  """
  @spec effective_config() :: map()
  def effective_config do
    case Workflow.load(Workflow.workflow_file_path()) do
      {:ok, workflow} -> deep_merge(workflow.config, overrides())
      {:error, _reason} -> overrides()
    end
  end

  @spec apply_overrides(map()) :: map()
  def apply_overrides(config) when is_map(config), do: deep_merge(config, overrides())

  @spec save(overrides(), profiles()) :: :ok | {:error, term()}
  def save(overrides, profiles \\ %{}) when is_map(overrides) and is_map(profiles) do
    GenServer.call(__MODULE__, {:save, overrides, profiles}, 30_000)
  end

  @spec clear() :: :ok | {:error, term()}
  def clear do
    GenServer.call(__MODULE__, :clear, 30_000)
  end

  @spec default_path() :: Path.t()
  def default_path do
    Application.get_env(:symphony_elixir, :settings_file) ||
      System.get_env("SYMPHONY_SETTINGS_FILE") ||
      if(File.dir?("/data"),
        do: "/data/settings.json",
        else: Path.join(File.cwd!(), @filename)
      )
  end

  @impl true
  def init(_opts) do
    path = default_path()
    state = read_state(path)
    :persistent_term.put(@state_key, state)
    {:ok, Map.put(state, :path, path)}
  end

  @impl true
  def handle_call({:save, overrides, profiles}, _from, state) do
    with :ok <- validate(overrides),
         :ok <- write_state(state.path, overrides, profiles) do
      new_state = %{overrides: overrides, profiles: profiles, path: state.path}
      :persistent_term.put(@state_key, new_state)
      reload_workflow()
      {:reply, :ok, new_state}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:clear, _from, state) do
    _ = File.rm(state.path)
    new_state = %{overrides: %{}, profiles: %{}, path: state.path}
    :persistent_term.put(@state_key, new_state)
    reload_workflow()
    {:reply, :ok, new_state}
  end

  @impl true
  def handle_info(_message, state), do: {:noreply, state}

  defp state do
    case :persistent_term.get(@state_key, :missing) do
      :missing -> read_state(default_path())
      state -> state
    end
  end

  defp read_state(path) do
    with {:ok, body} <- File.read(path),
         {:ok, decoded} when is_map(decoded) <- Jason.decode(body) do
      cond do
        is_map(decoded["overrides"]) or is_map(decoded["profiles"]) ->
          %{
            overrides: normalize_map(decoded["overrides"]),
            profiles: normalize_profiles(decoded["profiles"])
          }

        true ->
          %{overrides: normalize_map(decoded), profiles: %{}}
      end
    else
      _ -> %{overrides: %{}, profiles: %{}}
    end
  end

  defp normalize_map(value) when is_map(value), do: value
  defp normalize_map(_value), do: %{}

  defp normalize_profiles(value) when is_map(value) do
    Map.new(value, fn {kind, provider} -> {to_string(kind), normalize_map(provider)} end)
  end

  defp normalize_profiles(_value), do: %{}

  defp validate(overrides) do
    with {:ok, workflow} <- Workflow.load(Workflow.workflow_file_path()),
         {:ok, settings} <- Schema.parse(deep_merge(workflow.config, overrides)),
         :ok <- Config.validate_settings(settings) do
      :ok
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp write_state(path, overrides, profiles) do
    with :ok <- File.mkdir_p(Path.dirname(path)) do
      payload =
        Jason.encode!(%{"overrides" => overrides, "profiles" => profiles}, pretty: true)

      temp_path = path <> ".tmp"

      with :ok <- File.write(temp_path, payload) do
        _ = File.rm(path)

        case File.rename(temp_path, path) do
          :ok ->
            _ = File.chmod(path, 0o600)
            :ok

          {:error, reason} ->
            {:error, reason}
        end
      end
    end
  end

  defp reload_workflow do
    if Process.whereis(WorkflowStore) do
      case WorkflowStore.force_reload() do
        :ok ->
          :ok

        {:error, reason} ->
          Logger.warning("Saved settings but workflow reload failed: #{inspect(reason)}")
          :ok
      end
    else
      :ok
    end
  end

  defp deep_merge(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn
      "provider", _left_value, right_value -> right_value
      _key, left_value, right_value -> deep_merge(left_value, right_value)
    end)
  end

  defp deep_merge(_left, right), do: right
end
