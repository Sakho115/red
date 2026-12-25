defmodule Red.Ghost.Pipeline do
  @moduledoc """
  Composable backend middleware pipeline engine for Ghost.
  Executes sanitization, cryptographic session verification, and optional
  IPFS pinning (honestly reporting `:ipfs_not_configured` when unconfigured).
  """

  alias Red.Ghost.{Web3State, StorageBridge}

  @type action :: %{
          type: String.t(),
          payload: map(),
          user_session: map()
        }

  @doc """
  Runs an action through the Ghost pipeline hooks.
  """
  def run_pipeline(action, opts \\ []) do
    hooks =
      Keyword.get(opts, :hooks, [
        &sanitize_payload/1,
        &verify_crypto_session/1,
        &pin_if_needed/1
      ])

    Enum.reduce_while(hooks, {:ok, action}, fn hook, {:ok, current_action} ->
      case hook.(current_action) do
        {:ok, updated_action} -> {:cont, {:ok, updated_action}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  def sanitize_payload(%{payload: payload} = action) when is_map(payload) do
    clean_payload =
      Enum.into(payload, %{}, fn {k, v} ->
        clean_v = if is_binary(v), do: String.trim(v), else: v
        {k, clean_v}
      end)

    {:ok, %{action | payload: clean_payload}}
  end

  def verify_crypto_session(%{user_session: session} = action) when is_map(session) do
    case Web3State.verify_session(session) do
      {:ok, verified} -> {:ok, Map.put(action, :verified_session, verified)}
      error -> error
    end
  end

  def verify_crypto_session(_action), do: {:error, :unauthenticated}

  def pin_if_needed(%{payload: %{"pin_ipfs" => true} = payload} = action) do
    visibility = if Map.get(payload, "visibility") == "private", do: :private, else: :public

    case StorageBridge.pin_content(payload, visibility: visibility) do
      {:ok, pin_info} -> {:ok, Map.put(action, :ipfs_pin, pin_info)}
      {:error, reason} -> {:error, reason}
    end
  end

  def pin_if_needed(action), do: {:ok, action}
end
