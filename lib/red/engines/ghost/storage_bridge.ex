defmodule Red.Ghost.StorageBridge do
  @moduledoc """
  IPFS Storage Bridge for Ghost and Vault.

  Uses `Req` to talk to a configured Kubo HTTP API (`/api/v0/add`) or Pinata
  (`/pinning/pinFileToIPFS`) endpoint.

  When no IPFS provider is configured, pinning returns
  `{:error, :ipfs_not_configured}` honestly — it never fabricates a CID or
  simulates pinning success.

  Note: IPFS content addressing does not by itself establish legal copyright or
  ownership. Always distinguish between content author, SHA-256 digest, IPFS
  CID, wallet signature, optional on-chain attestation, and legal copyright.
  """

  require Logger

  @doc """
  Computes a SHA-256 integrity digest (hex-encoded) for verifying local payload
  integrity. This is NOT an IPFS CID.
  """
  def compute_sha256(payload) when is_binary(payload) do
    :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower)
  end

  def compute_sha256(payload) when is_map(payload) do
    payload |> Jason.encode!() |> compute_sha256()
  end

  @doc """
  Compatibility helper returning the deterministic SHA-256 digest prefixed with
  `sha256:` (never masquerading as a base58btc `Qm...` IPFS CID).
  """
  def compute_cid(payload) do
    "sha256:" <> compute_sha256(payload)
  end

  @doc """
  Returns the current IPFS configuration status.
  """
  def status do
    cfg = ipfs_config()
    provider = Keyword.get(cfg, :provider, "unconfigured")
    api_url = Keyword.get(cfg, :api_url)
    jwt = Keyword.get(cfg, :pinning_jwt)

    cond do
      provider == "kubo" and is_binary(api_url) and api_url != "" ->
        %{configured?: true, provider: :kubo, gateway_url: gateway_url()}

      provider == "pinata" and is_binary(jwt) and jwt != "" ->
        %{configured?: true, provider: :pinata, gateway_url: gateway_url()}

      true ->
        %{configured?: false, provider: :unconfigured, gateway_url: gateway_url()}
    end
  end

  @doc """
  Pins a binary or map payload to the configured IPFS provider.
  """
  def pin_content(payload, opts \\ []) do
    binary =
      cond do
        is_binary(payload) -> payload
        is_map(payload) -> Jason.encode!(payload)
        true -> to_string(payload)
      end

    filename = Keyword.get(opts, :filename, "red-content.json")
    visibility = Keyword.get(opts, :visibility, :public)

    if visibility == :private do
      {:error, :private_content_cannot_be_publicly_pinned}
    else
      case status() do
        %{configured?: true, provider: :kubo} ->
          pin_via_kubo(binary, filename)

        %{configured?: true, provider: :pinata} ->
          pin_via_pinata(binary, filename)

        %{configured?: false} ->
          {:error, :ipfs_not_configured}
      end
    end
  end

  @doc """
  Builds a public gateway URL for a verified CID.
  """
  def gateway_url_for(cid) when is_binary(cid) do
    base = String.trim_trailing(gateway_url(), "/")
    "#{base}/#{URI.encode(cid)}"
  end

  defp pin_via_kubo(binary, filename) do
    api_url = ipfs_config() |> Keyword.fetch!(:api_url) |> String.trim_trailing("/")
    url = "#{api_url}/api/v0/add?pin=true&cid-version=1"

    case Req.post(url,
           form_multipart: [file: {binary, filename: filename}],
           receive_timeout: 30_000
         ) do
      {:ok, %Req.Response{status: 200, body: %{"Hash" => cid}}} ->
        {:ok,
         %{
           cid: cid,
           provider: :kubo,
           pinned: true,
           sha256: compute_sha256(binary),
           size_bytes: byte_size(binary),
           timestamp: DateTime.utc_now(:second)
         }}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("[Ghost.StorageBridge] Kubo pin failed (#{status}): #{inspect(body)}")
        {:error, {:ipfs_http_error, status}}

      {:error, reason} ->
        Logger.warning("[Ghost.StorageBridge] Kubo pin error: #{inspect(reason)}")
        {:error, {:ipfs_request_failed, reason}}
    end
  end

  defp pin_via_pinata(binary, filename) do
    jwt = Keyword.fetch!(ipfs_config(), :pinning_jwt)
    url = "https://api.pinata.cloud/pinning/pinFileToIPFS"

    case Req.post(url,
           headers: [{"authorization", "Bearer #{jwt}"}],
           form_multipart: [file: {binary, filename: filename}],
           receive_timeout: 30_000
         ) do
      {:ok, %Req.Response{status: 200, body: %{"IpfsHash" => cid}}} ->
        {:ok,
         %{
           cid: cid,
           provider: :pinata,
           pinned: true,
           sha256: compute_sha256(binary),
           size_bytes: byte_size(binary),
           timestamp: DateTime.utc_now(:second)
         }}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("[Ghost.StorageBridge] Pinata pin failed (#{status}): #{inspect(body)}")
        {:error, {:ipfs_http_error, status}}

      {:error, reason} ->
        Logger.warning("[Ghost.StorageBridge] Pinata pin error: #{inspect(reason)}")
        {:error, {:ipfs_request_failed, reason}}
    end
  end

  defp ipfs_config do
    Application.get_env(:red, :ipfs, [])
  end

  defp gateway_url do
    ipfs_config() |> Keyword.get(:gateway_url, "https://ipfs.io/ipfs")
  end
end
