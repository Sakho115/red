defmodule Red.Accounts do
  @moduledoc """
  Functions for managing users.
  """
  alias Ecto.Changeset
  alias Red.Repo
  alias Red.Accounts.{Password, SkillEndorsement, User, UserKey, UserToken}
  alias Red.Sentinel.SessionVault
  alias Red.Workers.EmailWorker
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

  @doc """
  Retrieves a `User` by username (case-insensitive) or returns `nil`.
  """
  def get_user_by_username(username, preloads \\ []) when is_binary(username) do
    normalized = String.downcase(String.trim(username))

    User
    |> where([u], fragment("lower(?)", u.username) == ^normalized)
    |> Repo.one()
    |> case do
      %User{} = user -> Repo.preload(user, preloads)
      nil -> nil
    end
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
            token.inserted_at > ^expiration_timestamp and
            is_nil(user.suspended_at),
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
        where: key.key_id == ^key_id and is_nil(user.suspended_at)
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
    email = email |> String.trim() |> String.downcase()

    case Repo.get_by(User, email: email) do
      %User{suspended_at: %DateTime{}} ->
        {:error, :suspended}

      %User{} = user ->
        {:ok, user}

      nil ->
        if registration_open?() do
          create(%{email: email, username: default_username_from_email(email)})
        else
          {:error, :registration_closed}
        end
    end
  end

  @doc """
  Registers a new user with email, username, and validated password.
  """
  def register_with_password(attrs) when is_map(attrs) do
    if registration_open?() do
      %User{}
      |> User.registration_changeset(attrs)
      |> Repo.insert()
    else
      {:error, :registration_closed}
    end
  end

  @doc """
  Authenticates a user by email and password using constant-time verification.
  """
  def authenticate_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    normalized = email |> String.trim() |> String.downcase()
    user = Repo.get_by(User, email: normalized)

    cond do
      is_nil(user) ->
        Password.no_user_verify()
        {:error, :invalid_credentials}

      suspended?(user) ->
        Password.no_user_verify()
        {:error, :suspended}

      is_binary(user.password_hash) and Password.verify_password(password, user.password_hash) ->
        {:ok, user}

      true ->
        {:error, :invalid_credentials}
    end
  end

  def authenticate_by_email_and_password(_, _), do: {:error, :invalid_credentials}

  @doc """
  Sets or updates a user's password.
  """
  def set_user_password(%User{} = user, attrs) do
    user
    |> User.password_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Creates a single-use password reset token and returns the URL-safe token.
  """
  def create_password_reset_token(%User{} = user) do
    case create_token(%{type: :reset_password, user_id: user.id}) do
      {:ok, token} -> {:ok, Base.url_encode64(token.value, padding: false)}
      error -> error
    end
  end

  @doc """
  Dispatches a password reset email if an active account matches `email`.
  Always returns `{:ok, :dispatched}` to prevent account enumeration.
  """
  def dispatch_password_reset(email) when is_binary(email) do
    normalized = email |> String.trim() |> String.downcase()

    with %User{} = user <- Repo.get_by(User, email: normalized),
         false <- suspended?(user),
         {:ok, reset_token} <- create_password_reset_token(user) do
      %{kind: "reset_password", email: user.email, token: reset_token}
      |> EmailWorker.new()
      |> Oban.insert()
    end

    {:ok, :dispatched}
  end

  @doc """
  Verifies a password reset token (valid for 1 hour) without consuming it.
  """
  def verify_password_reset_token(encoded_token) when is_binary(encoded_token) do
    expiration_timestamp = get_expiration_timestamp({1, :hour})

    with {:ok, decoded} <- Base.url_decode64(encoded_token, padding: false),
         %UserToken{user: %User{} = user} <-
           Repo.one(
             from t in UserToken,
               where:
                 t.type == :reset_password and t.value == ^decoded and
                   t.inserted_at > ^expiration_timestamp,
               preload: [:user],
               order_by: [desc: t.inserted_at],
               limit: 1
           ) do
      if suspended?(user), do: {:error, :suspended}, else: {:ok, user}
    else
      _ -> {:error, :invalid_or_expired}
    end
  end

  def verify_password_reset_token(_), do: {:error, :invalid_or_expired}

  @doc """
  Resets a user's password from a valid token, invalidates all reset tokens,
  and revokes all active sessions across devices.
  """
  def reset_user_password(encoded_token, attrs) when is_binary(encoded_token) do
    case verify_password_reset_token(encoded_token) do
      {:ok, %User{} = user} ->
        Repo.transaction(fn ->
          case user |> User.password_changeset(attrs) |> Repo.update() do
            {:ok, updated_user} ->
              from(t in UserToken,
                where: t.user_id == ^user.id and t.type == :reset_password
              )
              |> Repo.delete_all()

              delete_all_user_sessions(user.id)
              updated_user

            {:error, changeset} ->
              Repo.rollback(changeset)
          end
        end)

      error ->
        error
    end
  end

  defp default_username_from_email(email) do
    [local | _] = String.split(email, "@")
    cleaned = Regex.replace(~r/[^a-zA-Z0-9_]/, local, "_")
    prefix = if String.length(cleaned) < 3, do: "red_#{cleaned}", else: cleaned
    "#{String.slice(prefix, 0, 14)}_#{:rand.uniform(9999)}"
  end

  defp registration_open? do
    if Process.whereis(Red.Zade.PolicyEnforcer) do
      Red.Zade.PolicyEnforcer.get(:registration_open) != false
    else
      true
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
        Repo.delete(token)
        if suspended?(user), do: {:error, :suspended}, else: {:ok, user}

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
  Verifies a single-use magic link token (valid for 15 minutes).
  Consumes the token upon verification and blocks suspended accounts.
  """
  def verify_user_magic_link(encoded_token) when is_binary(encoded_token) do
    expiration_timestamp = get_expiration_timestamp({15, :minute})

    case Base.url_decode64(encoded_token, padding: false) do
      {:ok, decoded_value} ->
        query =
          from(token in UserToken,
            where:
              token.type == :magic_link_token and
                token.value == ^decoded_value and
                token.inserted_at > ^expiration_timestamp,
            preload: [:user],
            order_by: [desc: token.inserted_at],
            limit: 1
          )

        case Repo.one(query) do
          %UserToken{user: %User{} = user} = token ->
            Repo.delete(token)
            if suspended?(user), do: {:error, :suspended}, else: {:ok, user}

          _ ->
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
  Revokes a single session owned by `user_id` and broadcasts a live disconnect.
  """
  def revoke_user_session(user_id, token_id) do
    query =
      from(t in UserToken,
        where: t.id == ^token_id and t.user_id == ^user_id and t.type == :session
      )

    case Repo.one(query) do
      %UserToken{} = token ->
        encoded = Base.encode64(token.value, padding: false)
        Repo.delete(token)
        SessionVault.broadcast_disconnect(encoded)
        :ok

      nil ->
        {:error, :not_found}
    end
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
        timezone: user.timezone,
        show_timezone: user.show_timezone,
        website: user.website,
        github_username: user.github_username,
        github_url: user.github_url,
        programming_languages: user.programming_languages,
        skills: user.skills,
        interests: user.interests,
        portfolio_links: user.portfolio_links,
        experience: user.experience,
        education: user.education,
        reputation_score: user.reputation_score,
        contribution_level: user.contribution_level,
        is_private: user.is_private,
        email_verified_at: user.email_verified_at,
        inserted_at: user.inserted_at
      },
      passkeys:
        list_user_keys(user.id)
        |> Enum.map(fn k -> %{id: k.id, label: k.label, last_used_at: k.last_used_at} end),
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
        "Off-chain data exported from PostgreSQL. " <>
          "Any optional public on-chain attestations remain immutable."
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
  Lists discoverable suggested users (excluding `exclude_user_id`, private, and suspended accounts).
  """
  def list_suggested_users(exclude_user_id, limit \\ 8) do
    from(u in User,
      where: u.id != ^exclude_user_id and u.is_private == false and is_nil(u.suspended_at),
      order_by: [desc: u.reputation_score, desc: u.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc """
  Registers a new user and persists their initial WebAuthn passkey in one transaction.
  """
  def register_with_passkey(user_attrs, %UserKey{} = key_struct) do
    register_with_passkey(user_attrs, %{
      key_id: key_struct.key_id,
      public_key: key_struct.public_key,
      label: key_struct.label || "Passkey"
    })
  end

  def register_with_passkey(user_attrs, key_attrs) when is_map(key_attrs) do
    if registration_open?() do
      Repo.transaction(fn ->
        with {:ok, user} <- %User{} |> User.changeset(user_attrs) |> Repo.insert(),
             key_params <- Map.put(key_attrs, :user_id, user.id),
             {:ok, _key} <- %UserKey{} |> UserKey.new_changeset(key_params) |> Repo.insert() do
          Repo.preload(user, :keys)
        else
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)
    else
      {:error, :registration_closed}
    end
  end

  @doc """
  Lists registered WebAuthn passkeys for a user.
  """
  def list_user_keys(user_id) do
    from(k in UserKey,
      where: k.user_id == ^user_id,
      order_by: [desc: k.last_used_at, desc: k.inserted_at]
    )
    |> Repo.all()
  end

  @doc """
  Deletes a WebAuthn passkey owned by `user_id`.
  """
  def delete_user_key(user_id, key_id) do
    case Repo.get_by(UserKey, id: key_id, user_id: user_id) do
      nil -> {:error, :not_found}
      key -> Repo.delete(key)
    end
  end

  @doc """
  Endorses a developer's technical skill (self-endorsements are forbidden).
  """
  def endorse_skill(endorser_id, user_id, skill) do
    %SkillEndorsement{}
    |> SkillEndorsement.changeset(%{
      endorser_id: endorser_id,
      user_id: user_id,
      skill: skill
    })
    |> Repo.insert()
  end

  @doc """
  Removes an existing peer skill endorsement.
  """
  def remove_endorsement(endorser_id, user_id, skill) do
    {count, _} =
      from(e in SkillEndorsement,
        where: e.endorser_id == ^endorser_id and e.user_id == ^user_id and e.skill == ^skill
      )
      |> Repo.delete_all()

    if count > 0, do: :ok, else: {:error, :not_found}
  end

  @doc """
  Aggregates skill endorsement counts and whether `viewer_id` endorsed each skill.
  """
  def list_skill_endorsements(user_id, viewer_id \\ nil) do
    rows =
      from(e in SkillEndorsement, where: e.user_id == ^user_id)
      |> Repo.all()

    rows
    |> Enum.group_by(& &1.skill)
    |> Enum.map(fn {skill, list} ->
      %{
        skill: skill,
        count: length(list),
        endorsed_by_viewer: Enum.any?(list, &(&1.endorser_id == viewer_id))
      }
    end)
    |> Enum.sort_by(fn entry -> {-entry.count, entry.skill} end)
  end

  @doc """
  Pins or unpins an authored post on a developer's profile.
  """
  def pin_post_for_user(%User{} = user, nil) do
    user
    |> User.changeset(%{pinned_post_id: nil})
    |> Repo.update()
  end

  def pin_post_for_user(%User{} = user, post_id) do
    case Repo.get_by(Red.Social.Post, id: post_id, user_id: user.id) do
      nil ->
        {:error, :forbidden_or_not_found}

      _post ->
        user
        |> User.changeset(%{pinned_post_id: post_id})
        |> Repo.update()
    end
  end

  @doc """
  Suspends or reinstates a user account. Suspending revokes all active sessions
  and triggers live WebSocket disconnects.
  """
  def set_user_suspension(%User{} = user, true, reason) do
    now = DateTime.utc_now(:second)

    sessions =
      from(t in UserToken, where: t.user_id == ^user.id and t.type == :session)
      |> Repo.all()

    with {:ok, updated} <-
           user
           |> User.system_changeset(%{
             suspended_at: now,
             suspended_reason: reason || "Policy violation"
           })
           |> Repo.update() do
      delete_all_user_sessions(user.id)

      Enum.each(sessions, fn t ->
        SessionVault.broadcast_disconnect(Base.encode64(t.value, padding: false))
      end)

      {:ok, updated}
    end
  end

  def set_user_suspension(%User{} = user, false, _reason) do
    user
    |> User.system_changeset(%{suspended_at: nil, suspended_reason: nil})
    |> Repo.update()
  end

  @doc """
  Searches users for administration moderation views.
  """
  def search_users_for_admin(query_str \\ "", limit \\ 40) do
    pattern = "%#{String.trim(query_str)}%"

    base =
      if String.trim(query_str) == "" do
        from(u in User)
      else
        from(u in User,
          where: ilike(u.username, ^pattern) or ilike(u.email, ^pattern)
        )
      end

    base
    |> order_by([u], desc: u.inserted_at)
    |> limit(^limit)
    |> Repo.all()
  end

  @doc """
  Returns true if the user account is currently suspended.
  """
  def suspended?(%User{suspended_at: %DateTime{}}), do: true
  def suspended?(_), do: false
end
