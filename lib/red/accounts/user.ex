defmodule Red.Accounts.User do
  @moduledoc """
  Schema representing a user account on Project Red.

  Uses `Ecto.ULID` primary keys to avoid sequential enumeration while preserving
  chronological sortability. Sensitive/programmatic fields (`reputation_score`,
  `contribution_level`, `role`, `email_verified_at`, `onboarding_completed_at`)
  are intentionally excluded from user-editable changesets to prevent mass assignment.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Red.Accounts.UserKey
  alias Red.Accounts.UserToken

  @type t :: %__MODULE__{
          id: binary(),
          email: String.t(),
          username: String.t(),
          inserted_at: NaiveDateTime.t(),
          updated_at: NaiveDateTime.t()
        }

  @roles ~w(member moderator admin)

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "users" do
    field :email, :string
    field :username, :string
    field :display_name, :string
    field :bio, :string
    field :location, :string
    field :website, :string
    field :social_links, :map, default: %{}
    field :skills, {:array, :string}, default: []
    field :interests, {:array, :string}, default: []
    field :avatar_url, :string
    field :banner_url, :string
    field :role, :string, default: "member"
    field :email_verified_at, :utc_datetime
    field :onboarding_completed_at, :utc_datetime
    field :is_private, :boolean, default: false
    field :settings, :map, default: %{}

    field :reputation_score, :integer, default: 0
    field :contribution_level, :string, default: "Beginner"

    has_many :keys, UserKey, preload_order: [desc: :last_used_at]
    has_many :tokens, UserToken, preload_order: [desc: :inserted_at]
    has_many :wallets, Red.Accounts.Wallet

    has_many :posts, Red.Social.Post
    has_many :follower_relationships, Red.Social.Follow, foreign_key: :following_id
    has_many :followers, through: [:follower_relationships, :follower]
    has_many :following_relationships, Red.Social.Follow, foreign_key: :follower_id
    has_many :following, through: [:following_relationships, :following]

    timestamps()
  end

  @doc false
  def changeset(user, attrs) do
    user
    |> cast(attrs, [
      :email,
      :username,
      :display_name,
      :bio,
      :location,
      :website,
      :social_links,
      :skills,
      :interests,
      :avatar_url,
      :banner_url,
      :is_private,
      :settings
    ])
    |> validate_required([:email, :username])
    |> validate_length(:email, min: 6, max: 120)
    |> validate_length(:username, min: 3, max: 20)
    |> validate_length(:display_name, max: 60)
    |> validate_length(:bio, max: 500)
    |> validate_length(:location, max: 80)
    |> validate_format(:username, ~r/^[a-zA-Z0-9_]+$/,
      message: "can only contain letters, numbers, and underscores"
    )
    |> validate_format(:email, ~r/@/)
    |> validate_safe_url(:website)
    |> update_change(:email, &String.downcase/1)
    |> unique_constraint(:email)
    |> unique_constraint(:username)
  end

  @doc """
  Changeset for completing user onboarding without allowing privilege escalation.
  """
  def onboarding_changeset(user, attrs) do
    user
    |> cast(attrs, [
      :username,
      :display_name,
      :bio,
      :location,
      :skills,
      :interests,
      :avatar_url
    ])
    |> validate_required([:username])
    |> validate_length(:username, min: 3, max: 20)
    |> validate_format(:username, ~r/^[a-zA-Z0-9_]+$/,
      message: "can only contain letters, numbers, and underscores"
    )
    |> validate_length(:display_name, max: 60)
    |> validate_length(:bio, max: 500)
    |> unique_constraint(:username)
    |> put_change(:onboarding_completed_at, DateTime.utc_now(:second))
  end

  @doc """
  Internal changeset for server-controlled reputation and verification updates.
  """
  def system_changeset(user, attrs) do
    user
    |> cast(attrs, [
      :role,
      :reputation_score,
      :contribution_level,
      :email_verified_at,
      :onboarding_completed_at
    ])
    |> validate_inclusion(:role, @roles)
    |> validate_number(:reputation_score, greater_than_or_equal_to: 0)
  end

  def roles, do: @roles

  defp validate_safe_url(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      if value in [nil, ""] or String.starts_with?(value, "https://") or
           String.starts_with?(value, "http://") do
        []
      else
        [{field, "must start with https:// or http://"}]
      end
    end)
  end
end
