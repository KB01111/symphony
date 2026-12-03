defmodule SymphonyElixirWeb.Auth do
  @moduledoc """
  Clerk-backed OAuth 2.0 / OpenID Connect authentication for the dashboard.

  Authentication is enabled when the Clerk environment variables are present.
  Set `SYMPHONY_AUTH_DISABLED=1` to bypass it for local development.
  """

  @session_user_key "symphony_user"
  @session_state_key "symphony_oauth_state"
  @session_verifier_key "symphony_oauth_verifier"
  @session_return_to_key "symphony_return_to"

  @default_scope "openid profile email"
  @request_timeout_ms 15_000

  @spec required?() :: boolean()
  def required? do
    not disabled?() and not is_nil(config())
  end

  @spec disabled?() :: boolean()
  def disabled? do
    case env("SYMPHONY_AUTH_DISABLED") do
      value when value in ["1", "true", "TRUE", "yes", "YES"] -> true
      _ -> false
    end
  end

  @spec session_user_key() :: String.t()
  def session_user_key, do: @session_user_key

  @spec session_state_key() :: String.t()
  def session_state_key, do: @session_state_key

  @spec session_verifier_key() :: String.t()
  def session_verifier_key, do: @session_verifier_key

  @spec session_return_to_key() :: String.t()
  def session_return_to_key, do: @session_return_to_key

  @doc false
  @spec config() :: map() | nil
  def config do
    with issuer when is_binary(issuer) <- env("CLERK_ISSUER"),
         client_id when is_binary(client_id) <- env("CLERK_CLIENT_ID"),
         client_secret when is_binary(client_secret) <- env("CLERK_CLIENT_SECRET"),
         redirect_uri when is_binary(redirect_uri) <- env("CLERK_REDIRECT_URI") do
      %{
        issuer: String.trim_trailing(issuer, "/"),
        client_id: client_id,
        client_secret: client_secret,
        redirect_uri: redirect_uri,
        scope: env("CLERK_SCOPE") || @default_scope
      }
    else
      _ -> nil
    end
  end

  @doc false
  @spec authorize_url() :: {String.t(), String.t(), String.t()}
  def authorize_url do
    config = config()
    state = random_token()
    verifier = random_token()

    params = [
      client_id: config.client_id,
      redirect_uri: config.redirect_uri,
      response_type: "code",
      scope: config.scope,
      state: state,
      code_challenge: pkce_challenge(verifier),
      code_challenge_method: "S256"
    ]

    url = config.issuer <> "/oauth/authorize?" <> URI.encode_query(params, :rfc3986)
    {url, state, verifier}
  end

  @doc false
  @spec exchange_code(String.t() | nil, String.t() | nil) :: {:ok, map()} | {:error, term()}
  def exchange_code(code, verifier) when is_binary(code) and is_binary(verifier) do
    config = config()

    with {:ok, access_token} <- request_token(config, code, verifier),
         {:ok, user} <- request_userinfo(config, access_token) do
      {:ok, user}
    end
  end

  def exchange_code(_code, _verifier), do: {:error, :invalid_callback}

  @doc false
  @spec authorize_user(map()) :: :ok | {:error, term()}
  def authorize_user(%{"email" => email}) when is_binary(email) do
    email = email |> String.trim() |> String.downcase()
    allowed_emails = allowed_values("SYMPHONY_ALLOWED_EMAILS")
    allowed_domains = allowed_values("SYMPHONY_ALLOWED_EMAIL_DOMAINS")

    cond do
      email == "" ->
        {:error, :missing_email}

      allowed_emails == [] and allowed_domains == [] ->
        :ok

      email in allowed_emails ->
        :ok

      Enum.any?(allowed_domains, &String.ends_with?(email, "@" <> &1)) ->
        :ok

      true ->
        {:error, :not_allowed}
    end
  end

  def authorize_user(_user), do: {:error, :missing_email}

  defp request_token(config, code, verifier) do
    options = [
      form: [
        grant_type: "authorization_code",
        code: code,
        redirect_uri: config.redirect_uri,
        client_id: config.client_id,
        client_secret: config.client_secret,
        code_verifier: verifier
      ],
      headers: [{"accept", "application/json"}],
      retry: false,
      receive_timeout: @request_timeout_ms
    ]

    case Req.post(config.issuer <> "/oauth/token", options) do
      {:ok, %Req.Response{status: 200, body: %{"access_token" => access_token}}} when is_binary(access_token) ->
        {:ok, access_token}

      {:ok, %Req.Response{status: 200, body: body}} ->
        {:error, {:invalid_token_response, body}}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {:token_exchange_failed, status, body}}

      {:error, reason} ->
        {:error, {:token_exchange_error, reason}}
    end
  end

  defp request_userinfo(config, access_token) do
    options = [
      headers: [
        {"authorization", "Bearer " <> access_token},
        {"accept", "application/json"}
      ],
      retry: false,
      receive_timeout: @request_timeout_ms
    ]

    case Req.get(config.issuer <> "/oauth/userinfo", options) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        normalize_user(body)

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {:userinfo_failed, status, body}}

      {:error, reason} ->
        {:error, {:userinfo_error, reason}}
    end
  end

  defp normalize_user(%{"sub" => sub} = body) when is_binary(sub) do
    {:ok,
     %{
       "sub" => sub,
       "email" => body["email"],
       "email_verified" => body["email_verified"],
       "name" => body["name"],
       "picture" => body["picture"]
     }}
  end

  defp normalize_user(body), do: {:error, {:invalid_userinfo_response, body}}

  defp random_token do
    :crypto.strong_rand_bytes(32)
    |> Base.url_encode64(padding: false)
  end

  defp pkce_challenge(verifier) do
    :sha256
    |> :crypto.hash(verifier)
    |> Base.url_encode64(padding: false)
  end

  defp allowed_values(name) do
    case env(name) do
      nil ->
        []

      value ->
        value
        |> String.split(",")
        |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
        |> Enum.reject(&(&1 == ""))
    end
  end

  defp env(name) do
    case System.get_env(name) do
      nil -> nil
      value -> if String.trim(value) == "", do: nil, else: String.trim(value)
    end
  end
end
