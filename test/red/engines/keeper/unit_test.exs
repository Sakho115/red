defmodule Red.Engines.Keeper.UnitTest do
  use ExUnit.Case, async: false

  alias Red.Keeper
  alias Red.Keeper.{Escrow, GasSponsor, Monetization, Wallet}

  setup do
    orig_web3 = Application.get_env(:red, :web3, [])

    on_exit(fn ->
      Application.put_env(:red, :web3, orig_web3)
    end)

    :ok
  end

  describe "Disabled financial operations by default" do
    test "Wallet, Escrow, GasSponsor, and Monetization fail closed when disabled" do
      web3 = Application.get_env(:red, :web3, [])
      Application.put_env(:red, :web3, Keyword.put(web3, :enable_keeper_finance, false))

      refute Wallet.enabled?()
      assert {:error, :finance_disabled} = Keeper.transfer("0x1", "0x2", 10)
      assert {:error, :finance_disabled} = Keeper.create_escrow("0x1", "0x2", 50, %{stage: 1})
      assert {:error, :finance_disabled} = Keeper.release_escrow("escrow_1")
      assert {:error, :finance_disabled} = Keeper.sponsor_user_operation(%{sender: "0x1"})
      assert {:error, :finance_disabled} = Keeper.tip_creator("0x1", "0x2", 5)
    end
  end

  describe "Input validation" do
    test "rejects zero, negative, and non-numeric amounts before checking config" do
      for bad_amount <- [0, -10, -0.5, "10", nil] do
        assert {:error, :invalid_amount} = Wallet.transfer("0x1", "0x2", bad_amount)
        assert {:error, :invalid_amount} = Escrow.create_escrow("0x1", "0x2", bad_amount)
        assert {:error, :invalid_amount} = Monetization.tip_creator("0x1", "0x2", bad_amount)
      end

      assert_raise FunctionClauseError, fn -> GasSponsor.sponsor_user_operation(:not_a_map) end
      assert_raise FunctionClauseError, fn -> Escrow.release_escrow(123) end
    end
  end

  describe "Enabled without configured external provider" do
    test "returns :provider_not_configured instead of fabricating transfers or hashes" do
      web3 = Application.get_env(:red, :web3, [])
      Application.put_env(:red, :web3, Keyword.put(web3, :enable_keeper_finance, true))

      assert Wallet.enabled?()
      assert {:error, :provider_not_configured} = Keeper.transfer("0x1", "0x2", 25.5)
      assert {:error, :provider_not_configured} = Keeper.create_escrow("0x1", "0x2", 100)
      assert {:error, :provider_not_configured} = Keeper.release_escrow("escrow_1")
      assert {:error, :provider_not_configured} = Keeper.sponsor_user_operation(%{sender: "0x1"})
      assert {:error, :provider_not_configured} = Keeper.tip_creator("0x1", "0x2", 2)
    end
  end
end
