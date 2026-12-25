defmodule Red.Sentinel.SessionVault do
  @moduledoc """
  Session revocation manager for Sentinel.
  Revokes session tokens in PostgreSQL and broadcasts revocation over PubSub.
  """

  alias Red.Accounts

  @doc """
  Revokes a session token (base64-encoded or raw binary) in the database and
  broadcasts a live disconnect signal across nodes.
  """
  def revoke_session(session_id) when is_binary(session_id) do
    decoded =
      case Base.decode64(session_id, padding: false) do
        {:ok, raw} -> raw
        :error -> session_id
      end

    deleted = Accounts.delete_session_token_value(decoded)

    broadcast_revocation(session_id)

    {:ok,
     %{
       session_id: session_id,
       revoked: true,
       tokens_deleted: deleted,
       timestamp: DateTime.utc_now(:second)
     }}
  rescue
    error ->
      {:error, {:revocation_failed, Exception.message(error)}}
  end

  defp broadcast_revocation(session_id) do
    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(Red.PubSub, "sentinel:revocations", {:revoke, session_id})
      RedWeb.Endpoint.broadcast("users_sessions:#{session_id}", "disconnect", %{})
    end
  end
end
