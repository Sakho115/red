defmodule RedWeb.FrontmanLive do
  @moduledoc """
  LiveView for the Red Frontman SDUI engine.
  Renders validated component layouts inside the standard `Layouts.app` shell.
  """
  use RedWeb, :live_view

  alias Red.Frontman
  import RedWeb.Frontman.LayoutEngine

  @impl true
  def mount(params, _session, socket) do
    slug = Map.get(params, "slug", "default")
    compiled_layout = Frontman.generate_layout(slug)

    {:ok,
     socket
     |> assign(:page_title, "Red Frontman • SDUI Engine")
     |> assign(:slug, slug)
     |> assign(:frontman_layout, compiled_layout)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    slug = Map.get(params, "slug", "default")
    compiled_layout = Frontman.generate_layout(slug)

    {:noreply,
     socket
     |> assign(:slug, slug)
     |> assign(:frontman_layout, compiled_layout)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.render_layout layout={@frontman_layout} />
    </Layouts.app>
    """
  end
end
