defmodule Red.Ghost.Engine do
  @moduledoc """
  Core execution engine for Ghost.
  Routes Web3 social actions through `Red.Ghost.Pipeline` and broadcasts
  real-time events over `Red.PubSub`.
  """

  alias Red.Ghost.Pipeline

  @doc """
  Executes a backend Web3 action through the Ghost pipeline.
  """
  def execute_action(action_type, payload, user_session \\ %{}) do
    action = %{
      type: to_string(action_type),
      payload: payload || %{},
      user_session: user_session || %{},
      executed_at: DateTime.utc_now(:second)
    }

    with :ok <- check_writes_enabled(),
         {:ok, processed_action} <- Pipeline.run_pipeline(action) do
      result = process_action_type(processed_action)
      broadcast_event(processed_action.type, result)
      {:ok, result}
    end
  end

  defp check_writes_enabled do
    if Process.whereis(Red.Zade.PolicyEnforcer) &&
         Red.Zade.PolicyEnforcer.get(:ghost_writes) == :disabled do
      {:error, :platform_read_only}
    else
      :ok
    end
  end

  defp process_action_type(%{type: "create_post", payload: payload} = action) do
    pin_info = Map.get(action, :ipfs_pin, %{})

    %{
      id: Ecto.ULID.generate(),
      content: Map.get(payload, "content", ""),
      author: Map.get(payload, "author", "anonymous"),
      cid: Map.get(pin_info, :cid),
      pin_status: if(pin_info[:pinned], do: :pinned, else: :not_pinned),
      timestamp: DateTime.utc_now(:second)
    }
  end

  defp process_action_type(%{type: "react", payload: payload}) do
    %{
      post_id: Map.get(payload, "post_id"),
      reaction: Map.get(payload, "reaction", "like"),
      count: 1
    }
  end

  defp process_action_type(%{type: type, payload: payload}) do
    %{
      type: type,
      status: :processed,
      data: payload
    }
  end

  defp broadcast_event(event_name, data) do
    if Process.whereis(Red.PubSub) do
      Phoenix.PubSub.broadcast(Red.PubSub, "ghost:events", {event_name, data})
    end
  end
end
