defmodule Red.Social.PostReaction do
  @moduledoc """
  Tracks likes and reactions on timeline posts.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "post_reactions" do
    field :kind, :string, default: "like"

    belongs_to :post, Red.Social.Post
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(reaction, attrs) do
    reaction
    |> cast(attrs, [:post_id, :user_id, :kind])
    |> validate_required([:post_id, :user_id, :kind])
    |> validate_inclusion(:kind, ~w(like celebrate insightful rocket))
    |> unique_constraint([:post_id, :user_id, :kind])
  end
end
