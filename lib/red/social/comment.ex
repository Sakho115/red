defmodule Red.Social.Comment do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "comments" do
    field :content, :string
    field :is_solution, :boolean, default: false
    field :code_snippet, :string
    field :code_language, :string
    field :upvotes_count, :integer, default: 0

    belongs_to :thread, Red.Social.Thread
    belongs_to :author, Red.Accounts.User
    belongs_to :parent, Red.Social.Comment

    has_many :replies, Red.Social.Comment, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(comment, attrs) do
    comment
    |> cast(attrs, [
      :content,
      :is_solution,
      :thread_id,
      :author_id,
      :parent_id,
      :code_snippet,
      :code_language,
      :upvotes_count
    ])
    |> validate_required([:content])
  end
end
