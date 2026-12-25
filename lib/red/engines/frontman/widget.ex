defmodule Red.Frontman.Widget do
  @moduledoc """
  Ecto schema for validated SDUI widgets belonging to a `Red.Frontman.Layout`.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_widget_types ~w(feed token_gate ipfs_vault chat_pane identity_card thread_discussion)

  schema "frontman_widgets" do
    field :widget_type, :string
    field :position, :integer, default: 0
    field :config, :map, default: %{}

    belongs_to :layout, Red.Frontman.Layout, foreign_key: :layout_id

    timestamps(type: :utc_datetime)
  end

  def changeset(widget, attrs) do
    widget
    |> cast(attrs, [:widget_type, :position, :config, :layout_id])
    |> validate_required([:widget_type, :layout_id])
    |> validate_inclusion(:widget_type, @valid_widget_types)
    |> validate_number(:position, greater_than_or_equal_to: 0)
  end

  def valid_widget_types, do: @valid_widget_types
end
