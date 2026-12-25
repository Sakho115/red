defmodule RedWeb.UI.Card do
  @moduledoc """
  Clean neutral surface card component for RedWeb.
  """
  use Phoenix.Component

  attr :class, :string, default: ""
  slot :inner_block, required: true

  def glass_card(assigns) do
    ~H"""
    <div class={["red-surface rounded-xl p-5 shadow-sm", @class]}>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
