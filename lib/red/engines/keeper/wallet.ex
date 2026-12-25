defmodule Red.Keeper.Wallet do
  @moduledoc """
  Wallet operation interface for Keeper.

  Disabled by default (`ENABLE_KEEPER_FINANCE=false`). Real-money or token
  transfers must not be simulated or exposed until a licensed provider,
  smart contract audit, and security review are completed.
  """

  def enabled? do
    Application.get_env(:red, :web3, [])
    |> Keyword.get(:enable_keeper_finance, false)
  end

  def transfer(_from_wallet, _to_wallet, amount) when not is_number(amount) or amount <= 0 do
    {:error, :invalid_amount}
  end

  def transfer(_from_wallet, _to_wallet, _amount) do
    if enabled?() do
      {:error, :provider_not_configured}
    else
      {:error, :finance_disabled}
    end
  end
end
