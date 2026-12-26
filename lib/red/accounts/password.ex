defmodule Red.Accounts.Password do
  @moduledoc """
  Pure-OTP PBKDF2-HMAC-SHA256 password hashing and constant-time verification.
  Uses `:crypto.pbkdf2_hmac/5` and `Plug.Crypto.secure_compare/2` without
  adding extra runtime dependencies.
  """

  @default_iterations 210_000
  @key_length 32
  @salt_length 16

  @doc """
  Hashes a plaintext password with a cryptographic random salt.
  """
  def hash_password(password) when is_binary(password) and byte_size(password) >= 8 do
    iterations = iterations()
    salt = :crypto.strong_rand_bytes(@salt_length)
    derived = :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, @key_length)

    "pbkdf2_sha256$#{iterations}$#{Base.encode64(salt)}$#{Base.encode64(derived)}"
  end

  @doc """
  Verifies a candidate plaintext password against a stored PBKDF2 hash.
  """
  def verify_password(password, stored_hash)
      when is_binary(password) and is_binary(stored_hash) do
    with ["pbkdf2_sha256", iter_str, salt_b64, expected_b64] <- String.split(stored_hash, "$"),
         {iterations, ""} when iterations > 0 <- Integer.parse(iter_str),
         {:ok, salt} <- Base.decode64(salt_b64),
         {:ok, expected} <- Base.decode64(expected_b64) do
      candidate = :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, byte_size(expected))
      Plug.Crypto.secure_compare(candidate, expected)
    else
      _ -> false
    end
  end

  def verify_password(_, _), do: false

  @doc """
  Performs a dummy hash comparison when no user record exists to reduce timing leaks.
  """
  def no_user_verify do
    :crypto.pbkdf2_hmac(
      :sha256,
      "red-dummy-timing-guard",
      "red-dummy-salt-0",
      iterations(),
      @key_length
    )

    false
  end

  defp iterations do
    Application.get_env(:red, __MODULE__, [])
    |> Keyword.get(:iterations, @default_iterations)
  end
end
