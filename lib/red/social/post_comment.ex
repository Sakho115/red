defmodule Red.Social.PostComment do
  @moduledoc """
  Nested comments/replies on timeline posts.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID

  schema "post_comments" do
    field :body, :string
    field :deleted_at, :utc_datetime

    belongs_to :post, Red.Social.Post
    belongs_to :user, Red.Accounts.User
    belongs_to :parent, Red.Social.PostComment
    has_many :replies, Red.Social.PostComment, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  def changeset(comment, attrs) do
    comment
    |> cast(attrs, [:post_id, :user_id, :parent_id, :body, :deleted_at])
    |> validate_required([:post_id, :user_id, :body])
    |> validate_length(:body, min: 1, max: 2000)
  end
end
