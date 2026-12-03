defmodule SymphonyElixirWeb.AuthHook do
  @moduledoc false

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [push_navigate: 2]

  alias SymphonyElixirWeb.Auth

  def on_mount(:default, _params, session, socket) do
    user = session[Auth.session_user_key()]

    if Auth.required?() and is_nil(user) do
      {:halt, push_navigate(socket, to: "/auth/login")}
    else
      {:cont, assign(socket, :current_user, user)}
    end
  end
end
