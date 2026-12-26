defmodule RedWeb do
  @moduledoc """
  The entrypoint for defining your web interface, such
  as controllers, components, channels, and so on.
  """

  def static_paths do
    ~w(assets fonts images uploads favicon.ico robots.txt manifest.webmanifest sw.js offline.html)
  end

  def router do
    quote do
      use Phoenix.Router, helpers: false

      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def channel do
    quote do
      use Phoenix.Channel
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      use Gettext, backend: RedWeb.Gettext

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView
      on_mount RedWeb.ProfileHandlers

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      use Gettext, backend: RedWeb.Gettext

      import Phoenix.HTML
      import RedWeb.CoreComponents
      import RedWeb.ServerComponents
      import RedWeb.MemberComponents
      import RedWeb.SkeletonComponents
      import RedWeb.AuthzHelpers
      import RedWeb.UI.Badge
      import RedWeb.UI.Card
      import RedWeb.Domain.FeedCard

      alias Phoenix.LiveView.JS
      alias RedWeb.Layouts

      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: RedWeb.Endpoint,
        router: RedWeb.Router,
        statics: RedWeb.static_paths()
    end
  end

  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
