defmodule Red.Ghost do
  @moduledoc """
  Red.Ghost Context: Public API for the Ghost Web3 Execution & Storage Engine.
  """

  alias Red.Ghost.{Engine, Worker, StorageBridge, Web3State}

  def dispatch(action_type, payload \\ %{}, user_session \\ %{}) do
    Engine.execute_action(action_type, payload, user_session)
  end

  def dispatch_async(task), do: Worker.dispatch_async(task)
  def verify_session(session), do: Web3State.verify_session(session)
  def valid_eth_address?(address), do: Web3State.valid_eth_address?(address)

  def build_siwe_message(address, nonce, opts \\ []),
    do: Web3State.build_siwe_message(address, nonce, opts)

  def evaluate_token_gate(user_state, gate_config),
    do: Web3State.evaluate_gate(user_state, gate_config)

  def ipfs_status, do: StorageBridge.status()
  def pin_to_ipfs(payload, opts \\ []), do: StorageBridge.pin_content(payload, opts)
  def compute_cid(payload), do: StorageBridge.compute_cid(payload)
  def compute_sha256(payload), do: StorageBridge.compute_sha256(payload)
  def gateway_url_for(cid), do: StorageBridge.gateway_url_for(cid)
end
