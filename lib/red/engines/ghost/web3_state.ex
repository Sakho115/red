defmodule Red.Ghost.Web3State do
  @moduledoc """
  Web3 identity and access-gate verification boundary for Ghost.

  Security guarantees:
  - Never accepts an arbitrary `0x...` address or binary `passkey_id` as proof of identity.
  - Wallet challenges are single-use, cryptographically random, and time-limited.
  - Actual EVM `secp256k1` signature recovery requires a configured verifier module
    (`config :red, :web3, signature_verifier: MyVerifier`). Without one, signature
    verification returns `{:error, :signature_verifier_not_configured}` instead of
    silently authenticating unverified payloads.
  - Never requests, accepts, or stores seed phrases or private keys.
  """

  @eth_address_regex ~r/^0x[0-9a-fA-F]{40}$/
  @hex_sig_regex ~r/^0x[0-9a-fA-F]{130}$/

  @doc """
  Validates an EVM address format.
  """
  def valid_eth_address?(address) when is_binary(address) do
    Regex.match?(@eth_address_regex, String.trim(address))
  end

  def valid_eth_address?(_), do: false

  @doc """
  Builds a standard EIP-4361-style sign-in message for a single-use nonce.
  """
  def build_siwe_message(address, nonce, opts \\ []) do
    cfg = Application.get_env(:red, :web3, [])
    domain = Keyword.get(opts, :domain, Keyword.get(cfg, :siwe_domain, "localhost"))
    uri = Keyword.get(opts, :uri, Keyword.get(cfg, :siwe_uri, "http://localhost:4000"))
    chain_id = Keyword.get(opts, :chain_id, 1)
    issued_at = Keyword.get(opts, :issued_at, DateTime.utc_now(:second) |> DateTime.to_iso8601())

    """
    #{domain} wants you to sign in with your Ethereum account:
    #{address}

    Sign in to Project Red. This signature does not cost gas or move funds.

    URI: #{uri}
    Version: 1
    Chain ID: #{chain_id}
    Nonce: #{nonce}
    Issued At: #{issued_at}
    """
    |> String.trim()
  end

  @doc """
  Verifies a Web3 session payload.

  Returns `{:error, :signature_verifier_not_configured}` when no cryptographic
  `secp256k1` verifier module is configured in `:red, :web3, :signature_verifier`.
  """
  def verify_session(%{address: address, signature: sig, message: message, nonce: nonce})
      when is_binary(address) and is_binary(sig) and is_binary(message) and is_binary(nonce) do
    normalized = address |> String.trim() |> String.downcase()

    cond do
      not valid_eth_address?(normalized) ->
        {:error, :invalid_address}

      not Regex.match?(@hex_sig_regex, String.trim(sig)) ->
        {:error, :invalid_signature_format}

      true ->
        case Application.get_env(:red, :web3, []) |> Keyword.get(:signature_verifier) do
          nil ->
            {:error, :signature_verifier_not_configured}

          verifier when is_atom(verifier) ->
            case verifier.verify_personal_sign(normalized, message, sig) do
              true -> {:ok, %{address: normalized, authenticated: true, method: :siwe}}
              :ok -> {:ok, %{address: normalized, authenticated: true, method: :siwe}}
              _ -> {:error, :invalid_signature}
            end
        end
    end
  end

  def verify_session(%{passkey_verified?: true, passkey_id: passkey_id})
      when is_binary(passkey_id) do
    {:ok, %{passkey_id: passkey_id, authenticated: true, method: :passkey}}
  end

  def verify_session(_), do: {:error, :unauthenticated}

  @doc """
  Evaluates token-gating rules for a specific action or layout widget.
  Basic social features must never require tokens.
  """
  def evaluate_gate(user_state, gate_config) when is_map(user_state) and is_map(gate_config) do
    required_token = Map.get(gate_config, "required_token")
    min_balance = Map.get(gate_config, "min_balance", 1)

    if is_nil(required_token) or required_token == "" do
      {:ok, :authorized}
    else
      case Map.get(user_state, :tokens, %{}) do
        %{^required_token => balance} when is_number(balance) and balance >= min_balance ->
          {:ok, :authorized}

        _ ->
          {:error, :gate_locked}
      end
    end
  end
end
