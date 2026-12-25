defmodule Red.Zade.Commander do
  @moduledoc """
  Zade.Commander — The Developer RPC Bridge.

  All cross-engine administrative actions go through here.
  No developer ever manually touches a running engine directly.
  Every command is validated, executed, and logged to AuditVault.
  """

  alias Red.Zade.{AuditVault, DefconController}

  @valid_commands ~w(
    flush_all_caches
    rebuild_feed_index
    ban_wallet
    unban_wallet
    set_royalty_split
    revoke_all_sessions
    trigger_defcon
    push_policy
    restart_engine
    broadcast_announcement
  )a

  @doc """
  Executes a named command targeting the engine ecosystem.
  All commands are logged to AuditVault automatically.

  ## Examples

      Zade.Commander.execute(:flush_all_caches)
      Zade.Commander.execute(:ban_wallet, %{address: "0xabc"})
      Zade.Commander.execute(:trigger_defcon, %{level: 2})
      Zade.Commander.execute(:set_royalty_split, %{creator: 85, platform: 15})
  """
  @spec execute(atom(), map(), String.t()) :: {:ok, map()} | {:error, atom()}
  def execute(command, payload \\ %{}, actor \\ "developer") do
    if command in @valid_commands do
      result = dispatch(command, payload)
      outcome = if match?({:ok, _}, result), do: :success, else: :failed
      AuditVault.record(command, :all, payload, outcome, actor)
      result
    else
      {:error, :unknown_command}
    end
  end

  @doc "Returns list of all valid Zade commands."
  def list_commands, do: @valid_commands

  # --- Internal Dispatch ---

  defp dispatch(:flush_all_caches, _payload) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:flush_caches, :all})
    {:ok, %{command: :flush_all_caches, status: :broadcast_sent}}
  end

  defp dispatch(:rebuild_feed_index, payload) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:rebuild_feed, payload})
    {:ok, %{command: :rebuild_feed_index, status: :broadcast_sent}}
  end

  defp dispatch(:ban_wallet, %{address: addr} = payload) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:ban_wallet, addr})
    {:ok, %{command: :ban_wallet, banned: addr, status: :broadcast_sent}}
  end

  defp dispatch(:unban_wallet, %{address: addr}) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:unban_wallet, addr})
    {:ok, %{command: :unban_wallet, unbanned: addr, status: :broadcast_sent}}
  end

  defp dispatch(:set_royalty_split, %{creator: c, platform: p}) when c + p == 100 do
    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "zade:commands",
      {:policy_update, :royalty_split, {c, p}}
    )

    {:ok, %{command: :set_royalty_split, creator: c, platform: p, status: :broadcast_sent}}
  end

  defp dispatch(:set_royalty_split, _), do: {:error, :royalty_must_total_100}

  defp dispatch(:revoke_all_sessions, _payload) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:revoke_all_sessions})
    {:ok, %{command: :revoke_all_sessions, status: :broadcast_sent}}
  end

  defp dispatch(:trigger_defcon, %{level: level}) when level in 1..5 do
    DefconController.set_level(level)
    {:ok, %{command: :trigger_defcon, level: level, status: :executed}}
  end

  defp dispatch(:trigger_defcon, _), do: {:error, :invalid_defcon_level}

  defp dispatch(:push_policy, %{key: key, value: value}) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:policy_update, key, value})
    {:ok, %{command: :push_policy, key: key, value: value, status: :broadcast_sent}}
  end

  defp dispatch(:restart_engine, %{engine: engine}) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:restart_engine, engine})
    {:ok, %{command: :restart_engine, engine: engine, status: :broadcast_sent}}
  end

  defp dispatch(:broadcast_announcement, %{message: msg}) do
    Phoenix.PubSub.broadcast(Red.PubSub, "zade:commands", {:announcement, msg})
    {:ok, %{command: :broadcast_announcement, message: msg, status: :broadcast_sent}}
  end

  defp dispatch(cmd, _), do: {:error, {:unhandled_command, cmd}}
end
