defmodule SymphonyElixirWeb.AuthController do
  @moduledoc """
  Clerk OAuth 2.0 authorization-code flow for the dashboard.
  """

  use Phoenix.Controller, formats: [:html]
  import Plug.Conn

  require Logger

  alias SymphonyElixirWeb.Auth

  @spec login(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def login(conn, params) do
    if Auth.required?() do
      {url, state, verifier} = Auth.authorize_url()
      return_to = safe_return_path(params["return_to"])

      conn
      |> maybe_store_return_to(return_to)
      |> put_session(Auth.session_state_key(), state)
      |> put_session(Auth.session_verifier_key(), verifier)
      |> redirect(external: url)
    else
      redirect(conn, to: "/")
    end
  end

  @spec callback(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def callback(conn, %{"code" => code, "state" => state}) do
    expected_state = get_session(conn, Auth.session_state_key())
    verifier = get_session(conn, Auth.session_verifier_key())

    with true <- valid_state?(state, expected_state),
         {:ok, user} <- Auth.exchange_code(code, verifier),
         :ok <- Auth.authorize_user(user) do
      return_to = get_session(conn, Auth.session_return_to_key()) || "/"

      conn
      |> configure_session(renew: true)
      |> put_session(Auth.session_user_key(), user)
      |> delete_session(Auth.session_state_key())
      |> delete_session(Auth.session_verifier_key())
      |> delete_session(Auth.session_return_to_key())
      |> redirect(to: safe_return_path(return_to) || "/")
    else
      false ->
        error_page(
          conn,
          400,
          "Sign-in expired",
          "The sign-in request expired or did not match. Please start again."
        )

      {:error, :not_allowed} ->
        error_page(
          conn,
          403,
          "Access denied",
          "This Clerk account is not allowed to access Symphony."
        )

      {:error, :missing_email} ->
        error_page(
          conn,
          403,
          "Email missing",
          "Clerk did not return an email address for this account."
        )

      {:error, reason} ->
        Logger.error("Clerk OAuth callback failed: #{inspect(reason)}")

        error_page(
          conn,
          502,
          "Sign-in failed",
          "Symphony could not complete the Clerk sign-in. Please try again."
        )
    end
  end

  def callback(conn, %{"error" => error} = params) do
    Logger.warning(
      "Clerk OAuth authorization failed: #{inspect(error)} #{inspect(params["error_description"])}"
    )

    error_page(conn, 401, "Sign-in cancelled", "The Clerk sign-in was cancelled or rejected.")
  end

  def callback(conn, params) do
    Logger.warning("Clerk OAuth callback missing parameters: #{inspect(Map.keys(params))}")

    error_page(conn, 400, "Invalid callback", "The sign-in callback was missing required values.")
  end

  @spec logout(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def logout(conn, _params) do
    conn
    |> configure_session(drop: true)
    |> redirect(to: "/auth/login")
  end

  defp valid_state?(state, expected) when is_binary(state) and is_binary(expected) do
    Plug.Crypto.secure_compare(state, expected)
  end

  defp valid_state?(_state, _expected), do: false

  defp maybe_store_return_to(conn, nil), do: conn

  defp maybe_store_return_to(conn, path) do
    put_session(conn, Auth.session_return_to_key(), path)
  end

  defp safe_return_path(path) when is_binary(path) do
    if String.starts_with?(path, "/") and not String.starts_with?(path, "//") and
         String.length(path) <= 2_000 do
      path
    end
  end

  defp safe_return_path(_path), do: nil

  defp error_page(conn, status, title, message) do
    body = """
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>#{Plug.HTML.html_escape(title)} · Symphony</title>
        <link rel="icon" type="image/png" sizes="128x128" href="/favicon.png" />
        <link rel="stylesheet" href="/dashboard.css" />
      </head>
      <body>
        <main class="app-shell">
          <section class="error-card auth-card">
            <p class="eyebrow">Symphony authentication</p>
            <h1 class="error-title">#{Plug.HTML.html_escape(title)}</h1>
            <p class="error-copy">#{Plug.HTML.html_escape(message)}</p>
            <p><a class="auth-link" href="/auth/login">Try signing in again</a></p>
          </section>
        </main>
      </body>
    </html>
    """

    conn
    |> put_resp_content_type("text/html")
    |> send_resp(status, body)
  end
end
