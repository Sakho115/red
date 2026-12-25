defmodule Red.Keeper.GasSponsor do
  @moduledoc """
  Account Abstraction (ERC-4337) Paymaster interface for Keeper.
  Disabled by default until a paymaster provider is configured.
  """

  alias Red.Keeper.Wallet

  def sponsor_user_operation(user_op) when is_map(user_op) do
    if Wallet.enabled?() do
      {:error, :provider_not_configured}
    else
      {:error, :finance_disabled}
    end
  end
end
