defmodule RedWeb.Frontman.LayoutEngine do
  @moduledoc """
  HEEx Layout Engine rendering validated Red Frontman SDUI layout schemas
  using the unified neutral light/dark design system.
  """
  use Phoenix.Component
  import RedWeb.Frontman.Web3Components

  attr :layout, :map, required: true

  def render_layout(assigns) do
    ~H"""
    <div class="min-h-screen bg-[var(--color-bg)] text-[var(--color-text)] p-4 sm:p-8">
      <div class="max-w-6xl mx-auto mb-8 flex flex-col sm:flex-row sm:items-center justify-between gap-4 border-b border-[var(--color-border)] pb-5">
        <div class="flex items-center gap-3">
          <div class="w-9 h-9 rounded-lg bg-[var(--color-primary)] text-white flex items-center justify-center font-bold text-sm">
            R
          </div>
          <div>
            <div class="flex items-center gap-2">
              <h1 class="text-xl font-bold tracking-tight">Red Frontman Engine</h1>
              <span class="px-2 py-0.5 rounded-full text-[11px] font-medium bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-[var(--color-text-muted)]">
                SDUI Schema
              </span>
            </div>
            <p class="text-xs text-[var(--color-text-muted)] mt-0.5">
              {@layout.title} · Validated component layout compiler
            </p>
          </div>
        </div>

        <div class="px-3 py-1.5 rounded-lg red-surface text-xs text-[var(--color-text-muted)]">
          Widgets Loaded: {length(@layout.widgets)}
        </div>
      </div>

      <div class="max-w-6xl mx-auto grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5">
        <%= for widget <- @layout.widgets do %>
          <%= case widget.widget_type do %>
            <% "identity_card" -> %>
              <.identity_card_widget config={widget.config} />
            <% "token_gate" -> %>
              <.token_gate_widget config={widget.config} />
            <% "feed" -> %>
              <.feed_widget config={widget.config} />
            <% "ipfs_vault" -> %>
              <.ipfs_vault_widget config={widget.config} />
            <% "chat_pane" -> %>
              <.chat_pane_widget config={widget.config} />
            <% "thread_discussion" -> %>
              <.thread_discussion_widget config={widget.config} />
            <% _ -> %>
              <div class="red-surface rounded-xl p-5 text-xs text-[var(--color-text-muted)]">
                Component Node: {widget.name}
              </div>
          <% end %>
        <% end %>
      </div>
    </div>
    """
  end
end
