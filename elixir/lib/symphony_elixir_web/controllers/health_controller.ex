defmodule SymphonyElixirWeb.HealthController do
  @moduledoc false

  use Phoenix.Controller, formats: [:html]

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params), do: send_resp(conn, 200, "ok")
end
