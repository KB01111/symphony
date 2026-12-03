defmodule SymphonyElixirWeb.Layouts do
  @moduledoc """
  Shared layouts for the observability dashboard.
  """

  use Phoenix.Component

  @spec root(map()) :: Phoenix.LiveView.Rendered.t()
  def root(assigns) do
    assigns =
      assigns
      |> assign_new(:page_title, fn -> "Symphony" end)
      |> assign(:csrf_token, Plug.CSRFProtection.get_csrf_token())
      |> assign(:dashboard_css_url, SymphonyElixirWeb.StaticAssets.dashboard_css_url())
      |> assign(:favicon_url, SymphonyElixirWeb.StaticAssets.favicon_url())

    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={@csrf_token} />
        <title><%= @page_title %></title>
        <link rel="icon" type="image/png" sizes="128x128" href={@favicon_url} />
        <script defer src="/vendor/phoenix_html/phoenix_html.js"></script>
        <script defer src="/vendor/phoenix/phoenix.js"></script>
        <script defer src="/vendor/phoenix_live_view/phoenix_live_view.js"></script>
        <script>
          window.addEventListener("DOMContentLoaded", function () {
            var csrfToken = document
              .querySelector("meta[name='csrf-token']")
              ?.getAttribute("content");

            if (!window.Phoenix || !window.LiveView) return;

            var liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
              params: {_csrf_token: csrfToken}
            });

            liveSocket.connect();
            window.liveSocket = liveSocket;
          });
        </script>
        <link rel="stylesheet" href={@dashboard_css_url} />
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end

  @spec app(map()) :: Phoenix.LiveView.Rendered.t()
  def app(assigns) do
    assigns =
      assigns
      |> assign_new(:current_user, fn -> nil end)
      |> assign_new(:active_page, fn -> nil end)

    ~H"""
    <main class="app-shell">
      <header class="topbar">
        <a class="brand" href="/">
          <span class="brand-mark">S</span>
          <span class="brand-name">Symphony</span>
        </a>

        <nav class="topbar-nav" aria-label="Primary">
          <a class={"nav-link" <> if(@active_page == :dashboard, do: " nav-link-active", else: "")} href="/">
            Dashboard
          </a>
          <a class={"nav-link" <> if(@active_page == :board, do: " nav-link-active", else: "")} href="/board">
            Board
          </a>
          <a class={"nav-link" <> if(@active_page == :settings, do: " nav-link-active", else: "")} href="/settings">
            Settings
          </a>
        </nav>

        <div class="topbar-account">
          <%= if @current_user do %>
            <span class="account-email">
              <%= @current_user["email"] || @current_user["name"] || "Signed in" %>
            </span>
            <a class="auth-link" href="/auth/logout">Sign out</a>
          <% end %>
        </div>
      </header>

      {@inner_content}
    </main>
    """
  end
end
