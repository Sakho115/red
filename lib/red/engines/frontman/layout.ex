defmodule Red.Frontman.Layout do
  @moduledoc """
  Ecto schema for validated server-driven UI (SDUI) layouts.
  Customization is restricted to structured component schemas and allowlisted CSS tokens.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "frontman_layouts" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :tree_schema, :map, default: %{}
    field :web3_rules, :map, default: %{}
    field :custom_css, :string
    field :code_template, :string
    field :is_active, :boolean, default: true

    belongs_to :user, Red.Accounts.User
    has_many :widgets, Red.Frontman.Widget, foreign_key: :layout_id

    timestamps(type: :utc_datetime)
  end

  def changeset(layout, attrs) do
    layout
    |> cast(attrs, [
      :name,
      :slug,
      :description,
      :tree_schema,
      :web3_rules,
      :custom_css,
      :code_template,
      :is_active,
      :user_id
    ])
    |> validate_required([:name, :slug])
    |> validate_length(:slug, min: 2, max: 100)
    |> validate_format(:slug, ~r/^[a-z0-9-]+$/,
      message: "must contain only lowercase letters, numbers, and hyphens"
    )
    |> unique_constraint(:slug)
  end
end
