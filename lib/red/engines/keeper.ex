defmodule Red.Keeper do
  @moduledoc """
  Red.Keeper Context: Public API for the Virtual Tokenomics & Smart Contract Engine.
  """

  alias Red.Keeper.{Wallet, GasSponsor, Escrow, Monetization, Worker}

  def transfer(from, to, amount), do: Wallet.transfer(from, to, amount)
  def sponsor_user_operation(user_op), do: GasSponsor.sponsor_user_operation(user_op)

  def create_escrow(depositor, beneficiary, amount, conds \\ %{}),
    do: Escrow.create_escrow(depositor, beneficiary, amount, conds)

  def release_escrow(id), do: Escrow.release_escrow(id)
  def tip_creator(tipper, creator, amount), do: Monetization.tip_creator(tipper, creator, amount)
  def tip_async(tipper, creator, amount), do: Worker.process_tip_async(tipper, creator, amount)
end
