defmodule Red.Accounts.UserToken do
  @moduledoc """
  Schema representing a session, OTP, magic link, or email verification token for a `User`.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Red.Accounts.User

  @type t :: %__MODULE__{
          id: binary(),
          type: atom(),
          value: binary(),
          user_id: binary(),
          inserted_at: NaiveDateTime.t()
        }

  @primary_key {:id, Ecto.ULID, autogenerate: true}
  @foreign_key_type Ecto.ULID
  schema "user_tokens" do
    field :type, Ecto.Enum,
      values: [:session, :otp, :magic_link_token, :email_verification, :reset_password],
      default: :session

    field :value, :binary
    field :device_name, :string
    field :user_agent, :string
    field :ip_address, :string
    belongs_to :user, User

    timestamps(updated_at: false)
  end

  @doc false
  def changeset(%__MODULE__{} = user_token, attrs) do
    user_token
    |> cast(attrs, [:type, :value, :user_id, :device_name, :user_agent, :ip_address])
    |> validate_required([:type])
    |> put_default_value()
    |> validate_required([:value])
    |> foreign_key_constraint(:user_id)
  end

  defp put_default_value(changeset) do
    case get_change(changeset, :type) || changeset.data.type do
      type when type in [:session, :magic_link_token, :email_verification, :reset_password] ->
        if get_change(changeset, :value) do
          changeset
        else
          put_change(changeset, :value, :crypto.strong_rand_bytes(64))
        end

      :otp ->
        changeset

      _ ->
        changeset
    end
  end
end
