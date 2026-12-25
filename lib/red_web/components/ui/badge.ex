defmodule RedWeb.UI.Badge do
  @moduledoc """
  Atomic badge HEEx components for RedWeb using safe explicit Tailwind classes.
  """
  use Phoenix.Component

  attr :color, :string, default: "neutral"
  slot :inner_block, required: true

  def status_badge(assigns) do
    classes =
      case assigns.color do
        "red" ->
          "bg-[var(--color-primary-soft)] text-[var(--color-primary)] border-[var(--color-primary)]/25"

        "purple" ->
          "bg-[var(--color-accent-soft)] text-[var(--color-accent)] border-[var(--color-accent)]/25"

        "indigo" ->
          "bg-[var(--color-accent-soft)] text-[var(--color-accent)] border-[var(--color-accent)]/25"

        "emerald" ->
          "bg-[var(--color-success-soft)] text-[var(--color-success)] border-[var(--color-success)]/25"

        "green" ->
          "bg-[var(--color-success-soft)] text-[var(--color-success)] border-[var(--color-success)]/25"

        "amber" ->
          "bg-[var(--color-warning-soft)] text-[var(--color-warning)] border-[var(--color-warning)]/25"

        _ ->
          "bg-[var(--color-surface-alt)] text-[var(--color-text-muted)] border-[var(--color-border)]"
      end

    assigns = assign(assigns, :classes, classes)

    ~H"""
    <span class={[
      "inline-flex items-center px-2.5 py-0.5 rounded-full text-[11px] font-medium border",
      @classes
    ]}>
      {render_slot(@inner_block)}
    </span>
    """
  end
end
