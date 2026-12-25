defmodule RedWeb.Domain.FeedCard do
  @moduledoc """
  Reusable compact feed card component for RedWeb.
  """
  use Phoenix.Component

  attr :author, :string, required: true
  attr :time_ago, :string, required: true
  attr :body, :string, required: true

  def post_card(assigns) do
    ~H"""
    <div class="red-surface rounded-xl p-4 hover:border-[var(--color-border-strong)] transition-colors">
      <div class="flex justify-between items-center text-xs mb-1.5">
        <span class="font-semibold text-[var(--color-text)]">{@author}</span>
        <span class="text-[var(--color-text-subtle)]">{@time_ago}</span>
      </div>
      <p class="text-sm text-[var(--color-text-muted)] leading-relaxed">{@body}</p>
    </div>
    """
  end
end
