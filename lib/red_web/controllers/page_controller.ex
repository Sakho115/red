defmodule RedWeb.PageController do
  use RedWeb, :controller

  def home(conn, _params) do
    render(conn, :home,
      page_title: "Project Red — Social Networking & Engineering Collaboration",
      layout: false
    )
  end

  def health(conn, _params) do
    json(conn, %{status: "ok", app: "red", timestamp: DateTime.utc_now(:second)})
  end
end
