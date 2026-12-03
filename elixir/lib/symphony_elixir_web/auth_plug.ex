defmodule SymphonyElixirWeb.AuthPlug do
  @moduledoc """
  Requires a Clerk-authenticated session for the dashboard and JSON API.

  API requests may also authenticate with `Authorization: Bearer <SYMPHONY_API_TOKEN>`.
  """

  import Plug.Conn
  import Phoenix.Controller, only: [redirect: 2]

  alias SymphonyElixirWeb.Auth

  @spec init(term()) :: term()
  def init(options), do: options

  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _options) do
    cond do
      not Auth.required?() ->
        assign(conn, :current_user, get_session(conn, Auth.session_user_key()))

      user = get_session(conn, Auth.session_user_key()) ->
        assign(conn, :current_user, user)

      api_request?(conn) and valid_api_token?(conn) ->
        assign(conn, :current_user, %{"email" => "api-token"})

      api_request?(conn) ->
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(
          401,
          Jason.encode!(%{
            error: %{code: "unauthorized", message: "Authentication required"}
          })
        )
        |> halt()

      true ->
        conn
        |> maybe_store_return_to()
        |> redirect(to: "/auth/login")
        |> halt()
    end
  end

  defp api_request?(conn) do
    String.starts_with?(conn.request_path, "/api/")
  end

  defp valid_api_token?(conn) do
    with token when is_binary(token) <- System.get_env("SYMPHONY_API_TOKEN"),
         true <- String.trim(token) != "",
         ["Bearer " <> provided] <- get_req_header(conn, "authorization") do
      Plug.Crypto.secure_compare(provided, String.trim(token))
    else
      _ -> false
    end
  end

  defp maybe_store_return_to(conn) do
    if conn.method == "GET" and safe_return_path?(conn.request_path) do
      path =
        case conn.query_string do
          "" -> conn.request_path
          query -> conn.request_path <> "?" <> query
        end

      put_session(conn, Auth.session_return_to_key(), path)
    else
      conn
    end
  end

  defp safe_return_path?(path) when is_binary(path) do
    String.starts_with?(path, "/") and not String.starts_with?(path, "//") and
      String.length(path) <= 2_000
  end

  defp safe_return_path?(_path), do: false
end
