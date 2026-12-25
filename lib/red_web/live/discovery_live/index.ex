defmodule RedWeb.DiscoveryLive.Index do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Server Discovery" type="grid" />
    """
  end
end

defmodule RedWeb.DiscoveryLive.Explore do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Explore Engineering Communities" type="grid" />
    """
  end
end
