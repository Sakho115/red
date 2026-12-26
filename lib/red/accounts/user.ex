defmodule Red.Accounts.User do
  @moduledoc """
  Schema representing a user account on Project Red.

  Uses `Ecto.ULID` primary keys to avoid sequential enumeration while preserving
  chronological sortability. Sensitive/programmatic fields (`reputation_score`,
  `contribution_level`, `role`, `email_verified_at`, `onboarding_completed_at`,
  `suspended_at`, `suspended_reason`, `password_hash`) are intentionally excluded
  from general profile changesets to prevent mass assignment.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Red.Accounts.{Password, UserKey, UserToken}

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
    field :password, :string, virtual: true, redact: true
    field :password_hash, :string, redact: true
    field :display_name, :string
    field :bio, :string
    field :location, :string
    field :timezone, :string
    field :show_timezone, :boolean, default: true
    field :website, :string
    field :github_username, :string
    field :github_url, :string
    field :social_links, :map, default: %{}
    field :portfolio_links, {:array, :map}, default: []
    field :programming_languages, {:array, :string}, default: []
    field :skills, {:array, :string}, default: []
    field :interests, {:array, :string}, default: []
    field :experience, {:array, :map}, default: []
    field :education, {:array, :map}, default: []
    field :avatar_url, :string
    field :banner_url, :string
    field :role, :string, default: "member"
    field :email_verified_at, :utc_datetime
    field :onboarding_completed_at, :utc_datetime
    field :is_private, :boolean, default: false
    field :settings, :map, default: %{}
    field :suspended_at, :utc_datetime
    field :suspended_reason, :string

    field :reputation_score, :integer, default: 0
    field :contribution_level, :string, default: "Beginner"

    belongs_to :pinned_post, Red.Social.Post

    has_many :keys, UserKey, preload_order: [desc: :last_used_at]
    has_many :tokens, UserToken, preload_order: [desc: :inserted_at]
    has_many :wallets, Red.Accounts.Wallet
    has_many :skill_endorsements, Red.Accounts.SkillEndorsement
    has_many :achievements, Red.Oracle.Achievement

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
      :timezone,
      :show_timezone,
      :website,
      :github_username,
      :github_url,
      :social_links,
      :portfolio_links,
      :programming_languages,
      :skills,
      :interests,
      :experience,
      :education,
      :avatar_url,
      :banner_url,
      :is_private,
      :settings,
      :pinned_post_id
    ])
    |> validate_required([:email, :username])
    |> validate_email_and_username()
    |> validate_length(:display_name, max: 60)
    |> validate_length(:bio, max: 500)
    |> validate_length(:location, max: 80)
    |> validate_length(:timezone, max: 80)
    |> validate_length(:github_username, max: 60)
    |> validate_safe_url(:website)
    |> validate_safe_url(:github_url)
    |> validate_media_path_or_url(:avatar_url)
    |> validate_media_path_or_url(:banner_url)
  end

  @doc """
  Changeset for email+password registration with strong password validation.
  """
  def registration_changeset(user, attrs) do
    user
    |> changeset(attrs)
    |> password_changeset(attrs)
  end

  @doc """
  Validates and hashes a plaintext `:password` into `:password_hash`.
  """
  def password_changeset(user, attrs) do
    user
    |> cast(attrs, [:password])
    |> validate_required([:password])
    |> validate_length(:password, min: 8, max: 72)
    |> validate_format(:password, ~r/[a-zA-Z]/, message: "must include at least one letter")
    |> validate_format(:password, ~r/[0-9]/, message: "must include at least one number")
    |> maybe_hash_password()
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
      :timezone,
      :programming_languages,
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
    |> validate_media_path_or_url(:avatar_url)
    |> unique_constraint(:username)
    |> put_change(:onboarding_completed_at, DateTime.utc_now(:second))
  end

  @doc """
  Internal changeset for server-controlled reputation, verification, role, and suspension updates.
  """
  def system_changeset(user, attrs) do
    user
    |> cast(attrs, [
      :role,
      :reputation_score,
      :contribution_level,
      :email_verified_at,
      :onboarding_completed_at,
      :suspended_at,
      :suspended_reason
    ])
    |> validate_inclusion(:role, @roles)
    |> validate_number(:reputation_score, greater_than_or_equal_to: 0)
  end

  def roles, do: @roles

  defp validate_email_and_username(changeset) do
    changeset
    |> update_change(:email, fn
      e when is_binary(e) -> e |> String.trim() |> String.downcase()
      e -> e
    end)
    |> update_change(:username, fn
      u when is_binary(u) -> String.trim(u)
      u -> u
    end)
    |> validate_length(:email, min: 6, max: 120)
    |> validate_length(:username, min: 3, max: 20)
    |> validate_format(:username, ~r/^[a-zA-Z0-9_]+$/,
      message: "can only contain letters, numbers, and underscores"
    )
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+\.[^\s]+$/)
    |> unique_constraint(:email)
    |> unique_constraint(:username)
  end

  defp maybe_hash_password(changeset) do
    password = get_change(changeset, :password)

    if changeset.valid? and is_binary(password) do
      changeset
      |> put_change(:password_hash, Password.hash_password(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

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

  defp validate_media_path_or_url(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      if value in [nil, ""] or String.starts_with?(value, "https://") or
           String.starts_with?(value, "http://") or String.starts_with?(value, "/") do
        []
      else
        [{field, "must be a safe path or http(s) URL"}]
      end
    end)
  end
end
