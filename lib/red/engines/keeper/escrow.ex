defmodule Red.Keeper.Escrow do
  @moduledoc """
  Escrow interface for Keeper. Disabled by default until an audited smart
  contract or licensed escrow provider is configured.
  """

  alias Red.Keeper.Wallet

  def create_escrow(depositor, beneficiary, amount, release_conditions \\ %{})

  def create_escrow(_depositor, _beneficiary, amount, _release_conditions)
      when is_number(amount) and amount > 0 do
    if Wallet.enabled?() do
      {:error, :provider_not_configured}
    else
      {:error, :finance_disabled}
    end
  end

  def create_escrow(_depositor, _beneficiary, _amount, _release_conditions) do
    {:error, :invalid_amount}
  end

  def release_escrow(escrow_id) when is_binary(escrow_id) do
    if Wallet.enabled?() do
      {:error, :provider_not_configured}
    else
      {:error, :finance_disabled}
    end
  end
end
