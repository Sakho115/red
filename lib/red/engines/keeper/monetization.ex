defmodule Red.Keeper.Monetization do
  @moduledoc """
  Creator monetization & tipping interface for Keeper.
  Disabled by default (`ENABLE_KEEPER_FINANCE=false`).
  """

  alias Red.Keeper.Wallet

  def tip_creator(_tipper, _creator, amount) when is_number(amount) and amount > 0 do
    if Wallet.enabled?() do
      {:error, :provider_not_configured}
    else
      {:error, :finance_disabled}
    end
  end

  def tip_creator(_tipper, _creator, _amount), do: {:error, :invalid_amount}
end
