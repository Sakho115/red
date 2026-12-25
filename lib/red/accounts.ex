defmodule Red.Accounts do
  @moduledoc """
  Functions for managing users.
  """
  alias Ecto.Changeset
  alias Red.Repo
  alias Red.Accounts.User
  alias Red.Accounts.UserToken
  import Ecto.Query

  @token_expiration {24, :hour}
  @rate_limit_table :red_rate_limit

  @doc """
  Increments and checks the rate limit for a given key.
  Returns `{:ok, count}` if under limit, or `{:error, :rate_limited}`.
  """
  def check_rate_limit(key, max_attempts, scale_ms) do
    now = System.system_time(:millisecond)
    clean_expired_limits(key, now - scale_ms)

    # Insert new attempt
    attempt_id = Ecto.ULID.generate()
    :ets.insert(@rate_limit_table, {{key, attempt_id}, now})

    # Count recent attempts
    count = count_attempts(key)

    if count > max_attempts do
      {:error, :rate_limited}
    else
      {:ok, count}
    end
  end

  defp clean_expired_limits(key, threshold) do
    # Match pattern for {{key, _}, time}
    match_spec = [{{{key, :_}, :"$1"}, [{:<, :"$1", threshold}], [true]}]
    :ets.select_delete(@rate_limit_table, match_spec)
  end

  defp count_attempts(key) do
    match_spec = [{{{key, :_}, :_}, [], [true]}]
    :ets.select_count(@rate_limit_table, match_spec)
  end

  @doc """
  Returns all `User` records with optional preloads.
  """
  @spec list(preloads :: list()) :: [User.t()]
  def list(preloads \\ []) when is_list(preloads) do
    User
    |> Repo.all()
    |> Repo.preload(preloads)
  end

  @doc """
  Inserts a new `User` into the repo.
  """
  @spec create(attrs :: map()) :: {:ok, User.t()} | {:error, Changeset.t()}
  def create(attrs) do
    %User{}
    |> User.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Retrieves a `User` from the repo.
  """
  @spec get(id :: binary(), preloads :: list()) :: {:ok, User.t()} | {:error, :not_found}
  def get(id, preloads \\ []) do
    result =
      User
      |> Repo.get(id)
      |> Repo.preload(preloads)

    case result do
      %User{} ->
        {:ok, result}

      nil ->
        {:error, :not_found}
    end
  end

  @doc """
  Retrieves a `User` by their username.
  Raises if not found.
  """
  def get_user_by_username!(username, preloads \\ []) do
    User
    |> Repo.get_by!(username: username)
    |> Repo.preload(preloads)
  end

  defp get_expiration_timestamp({expiration, unit} \\ @token_expiration) do
    NaiveDateTime.utc_now()
    |> NaiveDateTime.add(-expiration, unit)
  end

  @doc """
  Retrieves a `User` by querying a valid token.
  """
  @spec get_by_token(raw_value :: binary(), type :: atom()) ::
          {:ok, User.t()} | {:error, :not_found}
  def get_by_token(raw_value, type \\ :session) when is_binary(raw_value) do
    expiration_timestamp = get_expiration_timestamp()

    query =
      from(user in User,
        join: token in assoc(user, :tokens),
        where:
          token.value == ^raw_value and
            token.type == ^type and
            token.inserted_at > ^expiration_timestamp,
        order_by: [desc: token.inserted_at],
        limit: 1
      )

    case Repo.one(query) do
      %User{} = user ->
        {:ok, user}

      nil ->
        {:error, :not_found}
    end
  end

  @doc """
  Deletes a single `UserToken`.
  """
  @spec delete_token(token :: UserToken.t()) :: {:ok, UserToken.t()} | {:error, Changeset.t()}
  def delete_token(%UserToken{} = token) do
    Repo.delete(token)
  end

  @doc """
  Deletes all `UserToken`s which have expired.
  """
  @spec delete_all_expired_tokens :: {non_neg_integer(), term()}
  def delete_all_expired_tokens do
    expiration_timestamp = get_expiration_timestamp()

    UserToken
    |> where([t], t.inserted_at <= ^expiration_timestamp)
    |> Repo.delete_all()
  end

  @doc """
  Retrieves a `User` by querying an associated `:key_id`.
  """
  @spec get_by_key_id(key_id :: binary()) :: {:ok, User.t()} | {:error, :not_found}
  def get_by_key_id(key_id) when is_binary(key_id) do
    query =
      from(user in User,
        join: key in assoc(user, :keys),
        preload: [:keys],
        where: key.key_id == ^key_id
      )

    case Repo.one(query) do
      %User{} = user ->
        {:ok, user}

      nil ->
        {:error, :not_found}
    end
  end

  @doc """
  Modifies an existing `User` in the repo.
  """
  @spec update(user :: User.t(), attrs :: map()) :: {:ok, User.t()} | {:error, Changeset.t()}
  def update(%User{} = user, attrs) do
    user
    |> User.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Removes an existing `User` from the repo.
  """
  @spec delete(user :: User.t()) :: {:ok, User.t()} | {:error, Changeset.t()}
  def delete(%User{} = user) do
    Repo.delete(user)
  end

  # USER TOKENS

  @doc """
  Inserts a new `UserToken` into the repo.
  """
  @spec create_token(attrs :: map()) :: {:ok, UserToken.t()} | {:error, Changeset.t()}
  def create_token(attrs) do
    %UserToken{}
    |> UserToken.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Deletes all session tokens belonging to a user.
  """
  def delete_all_user_sessions(user_id) do
    from(token in UserToken, where: token.user_id == ^user_id and token.type == :session)
    |> Repo.delete_all()
  end

  # ============================
  # PASSWORDLESS / OTP FLOW
  # ============================

  @doc """
  Finds a user by email, or creates one if it doesn't exist.
  """
  def create_or_get_user(email) when is_binary(email) do
    email = String.downcase(email)

    case Repo.get_by(User, email: email) do
      %User{} = user ->
        {:ok, user}

      nil ->
        [username_base | _] = String.split(email, "@")
        create(%{email: email, username: "#{username_base}_#{:rand.uniform(9999)}"})
    end
  end

  @doc """
  Generates a 6-digit OTP for the given user, stores its hash,
  and returns the raw 6-digit code to be emailed.
  """
  def generate_user_otp(%User{} = user) do
    # Generate 6 digit random number (as string)
    code = Integer.to_string(Enum.random(100_000..999_999))
    hashed_code = :crypto.hash(:sha256, code)

    token_attrs = %{
      type: :otp,
      value: hashed_code,
      user_id: user.id
    }

    case create_token(token_attrs) do
      {:ok, _token} -> {:ok, code}
      error -> error
    end
  end

  @doc """
  Verifies a 6-digit OTP provided by the user (valid for 5 minutes).
  """
  def verify_user_otp(%User{} = user, code) when is_binary(code) do
    hashed_code = :crypto.hash(:sha256, code)
    expiration_timestamp = get_expiration_timestamp({5, :minute})

    query =
      from(token in UserToken,
        where:
          token.user_id == ^user.id and
            token.type == :otp and
            token.value == ^hashed_code and
            token.inserted_at > ^expiration_timestamp,
        order_by: [desc: token.inserted_at],
        limit: 1
      )

    case Repo.one(query) do
      %UserToken{} = token ->
        # Optional: delete the token once it's used so it can't be reused
        Repo.delete(token)
        {:ok, user}

      nil ->
        {:error, :invalid_or_expired}
    end
  end

  @doc """
  Generates a magic link token. Since the changeset automatically populates
  the `value` for magic link tokens, we just grab it.
  """
  def generate_user_magic_link(%User{} = user) do
    token_attrs = %{
      type: :magic_link_token,
      user_id: user.id
    }

    case create_token(token_attrs) do
      {:ok, token} -> {:ok, Base.url_encode64(token.value, padding: false)}
      error -> error
    end
  end

  @doc """
  Verifies a magic link token (valid for 15 minutes).
  """
  def verify_user_magic_link(encoded_token) when is_binary(encoded_token) do
    expiration_timestamp = get_expiration_timestamp({15, :minute})

    case Base.url_decode64(encoded_token, padding: false) do
      {:ok, decoded_value} ->
        query =
          from(user in User,
            join: token in assoc(user, :tokens),
            where:
              token.type == :magic_link_token and
                token.value == ^decoded_value and
                token.inserted_at > ^expiration_timestamp,
            order_by: [desc: token.inserted_at],
            limit: 1
          )

        case Repo.one(query) do
          %User{} = user ->
            {:ok, user}

          nil ->
            {:error, :invalid_or_expired}
        end

      _ ->
        {:error, :invalid_token_format}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking profile changes.
  """
  def change_user_profile(%User{} = user, attrs \\ %{}) do
    User.changeset(user, attrs)
  end

  @doc """
  Updates a user's profile.
  """
  def update_user_profile(%User{} = user, attrs) do
    user
    |> User.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Checks whether a username is valid and available.
  """
  def username_available?(username) when is_binary(username) do
    trimmed = String.trim(username)

    cond do
      String.length(trimmed) < 3 or String.length(trimmed) > 20 ->
        false

      not Regex.match?(~r/^[a-zA-Z0-9_]+$/, trimmed) ->
        false

      true ->
        not Repo.exists?(
          from u in User, where: fragment("lower(?)", u.username) == ^String.downcase(trimmed)
        )
    end
  end

  def username_available?(_), do: false

  @doc """
  Completes onboarding for a user without modifying privileged fields.
  """
  def complete_onboarding(%User{} = user, attrs) do
    user
    |> User.onboarding_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a single session token by its raw binary value.
  Returns the number of deleted tokens.
  """
  def delete_session_token_value(raw_value) when is_binary(raw_value) do
    {count, _} =
      from(t in UserToken, where: t.type == :session and t.value == ^raw_value)
      |> Repo.delete_all()

    count
  end

  @doc """
  Lists active session tokens for a user (newest first). Raw values are never exposed in UI.
  """
  def list_user_sessions(user_id) do
    expiration_timestamp = get_expiration_timestamp()

    from(t in UserToken,
      where:
        t.user_id == ^user_id and t.type == :session and t.inserted_at > ^expiration_timestamp,
      order_by: [desc: t.inserted_at],
      select: %{
        id: t.id,
        device_name: t.device_name,
        ip_address: t.ip_address,
        user_agent: t.user_agent,
        inserted_at: t.inserted_at
      }
    )
    |> Repo.all()
  end

  @doc """
  Revokes a single session owned by `user_id`.
  """
  def revoke_user_session(user_id, token_id) do
    {count, _} =
      from(t in UserToken,
        where: t.id == ^token_id and t.user_id == ^user_id and t.type == :session
      )
      |> Repo.delete_all()

    if count > 0, do: :ok, else: {:error, :not_found}
  end

  @doc """
  Creates an email verification token and returns the URL-safe encoded string.
  """
  def create_email_verification_token(%User{} = user) do
    case create_token(%{type: :email_verification, user_id: user.id}) do
      {:ok, token} -> {:ok, Base.url_encode64(token.value, padding: false)}
      error -> error
    end
  end

  @doc """
  Verifies an email verification token and stamps `email_verified_at`.
  """
  def verify_email_token(encoded_token) when is_binary(encoded_token) do
    expiration_timestamp = get_expiration_timestamp({24, :hour})

    with {:ok, decoded} <- Base.url_decode64(encoded_token, padding: false),
         %UserToken{} = token <-
           Repo.one(
             from t in UserToken,
               where:
                 t.type == :email_verification and t.value == ^decoded and
                   t.inserted_at > ^expiration_timestamp,
               preload: [:user]
           ) do
      {:ok, updated_user} =
        token.user
        |> User.system_changeset(%{email_verified_at: DateTime.utc_now(:second)})
        |> Repo.update()

      Repo.delete(token)
      {:ok, updated_user}
    else
      _ -> {:error, :invalid_or_expired}
    end
  end

  @doc """
  Exports user account data in a portable map (excluding secrets and raw tokens).
  """
  def export_user_data(%User{} = user) do
    %{
      account: %{
        id: user.id,
        email: user.email,
        username: user.username,
        display_name: user.display_name,
        bio: user.bio,
        location: user.location,
        website: user.website,
        skills: user.skills,
        interests: user.interests,
        reputation_score: user.reputation_score,
        contribution_level: user.contribution_level,
        is_private: user.is_private,
        inserted_at: user.inserted_at
      },
      wallets:
        list_wallets(user.id)
        |> Enum.map(
          &%{
            address: &1.address,
            chain_id: &1.chain_id,
            label: &1.label,
            is_primary: &1.is_primary,
            verified_at: &1.verified_at
          }
        ),
      exported_at: DateTime.utc_now(:second),
      notice:
        "Off-chain data exported from PostgreSQL. Any optional public on-chain attestations remain immutable."
    }
  end

  @doc """
  Lists all linked wallets for a user.
  """
  def list_wallets(user_id) do
    from(w in Red.Accounts.Wallet,
      where: w.user_id == ^user_id,
      order_by: [desc: w.is_primary, desc: w.inserted_at]
    )
    |> Repo.all()
  end

  @doc """
  Issues a single-use, 10-minute expiring SIWE challenge for a wallet address.
  """
  def create_wallet_challenge(address, user_id \\ nil) when is_binary(address) do
    normalized = address |> String.trim() |> String.downcase()

    if Red.Ghost.valid_eth_address?(normalized) do
      nonce = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
      message = Red.Ghost.build_siwe_message(normalized, nonce)
      expires_at = DateTime.utc_now(:second) |> DateTime.add(600, :second)

      %Red.Accounts.WalletChallenge{}
      |> Red.Accounts.WalletChallenge.changeset(%{
        user_id: user_id,
        address: normalized,
        nonce: nonce,
        message: message,
        expires_at: expires_at
      })
      |> Repo.insert()
    else
      {:error, :invalid_address}
    end
  end

  @doc """
  Verifies a signed single-use challenge via `Red.Ghost.verify_session/1` and
  links the wallet to `user_id`. Returns `{:error, :signature_verifier_not_configured}`
  when no cryptographic verifier is configured.
  """
  def verify_and_link_wallet(user_id, nonce, signature) do
    now = DateTime.utc_now(:second)

    challenge =
      Repo.one(
        from c in Red.Accounts.WalletChallenge,
          where: c.nonce == ^nonce and is_nil(c.consumed_at) and c.expires_at > ^now
      )

    case challenge do
      nil ->
        {:error, :invalid_or_expired_challenge}

      %Red.Accounts.WalletChallenge{} = c ->
        session_payload = %{
          address: c.address,
          signature: signature,
          message: c.message,
          nonce: c.nonce
        }

        case Red.Ghost.verify_session(session_payload) do
          {:ok, %{address: verified_address}} ->
            Repo.transaction(fn ->
              c
              |> Ecto.Changeset.change(%{consumed_at: now})
              |> Repo.update!()

              has_primary? =
                Repo.exists?(
                  from w in Red.Accounts.Wallet,
                    where: w.user_id == ^user_id and w.is_primary == true
                )

              %Red.Accounts.Wallet{}
              |> Red.Accounts.Wallet.changeset(%{
                user_id: user_id,
                address: verified_address,
                is_primary: not has_primary?,
                verified_at: now,
                last_signed_at: now
              })
              |> Repo.insert!()
            end)

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  @doc """
  Marks one of the user's linked wallets as primary.
  """
  def set_primary_wallet(user_id, wallet_id) do
    Repo.transaction(fn ->
      from(w in Red.Accounts.Wallet, where: w.user_id == ^user_id)
      |> Repo.update_all(set: [is_primary: false])

      case Repo.get_by(Red.Accounts.Wallet, id: wallet_id, user_id: user_id) do
        nil -> Repo.rollback(:not_found)
        wallet -> wallet |> Ecto.Changeset.change(%{is_primary: true}) |> Repo.update!()
      end
    end)
  end

  @doc """
  Unlinks a wallet owned by `user_id`.
  """
  def unlink_wallet(user_id, wallet_id) do
    case Repo.get_by(Red.Accounts.Wallet, id: wallet_id, user_id: user_id) do
      nil -> {:error, :not_found}
      wallet -> Repo.delete(wallet)
    end
  end

  @doc """
  Returns total user count for the admin dashboard.
  """
  def count_users, do: Repo.aggregate(User, :count)

  @doc """
  Lists recent users for administration (excludes sensitive tokens).
  """
  def list_recent_users(limit \\ 25) do
    from(u in User, order_by: [desc: u.inserted_at], limit: ^limit)
    |> Repo.all()
  end

  @doc """
  Lists discoverable suggested users (excluding `exclude_user_id` and private accounts).
  """
  def list_suggested_users(exclude_user_id, limit \\ 8) do
    from(u in User,
      where: u.id != ^exclude_user_id and u.is_private == false,
      order_by: [desc: u.reputation_score, desc: u.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end
end
