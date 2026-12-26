defmodule Red.Social.HiddenPost do
  @moduledoc """
  Per-user hidden post record so users can dismiss posts from their timeline.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "hidden_posts" do
    belongs_to :post, Red.Social.Post
    belongs_to :user, Red.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(hidden, attrs) do
    hidden
    |> cast(attrs, [:post_id, :user_id])
    |> validate_required([:post_id, :user_id])
    |> unique_constraint([:post_id, :user_id])
  end
end
