defmodule RedWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint RedWeb.Endpoint

      use RedWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import RedWeb.ConnCase
    end
  end

  setup tags do
    Red.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end


  @doc """
  Logs the given `user` into the `conn`.
  """
  def log_in_user(conn, user) do
    {:ok, user_token} =
      Red.Accounts.create_token(%{
        user_id: user.id,
        type: :session
      })

    conn
    |> Plug.Test.init_test_session(user_token: Base.encode64(user_token.value, padding: false))
  end

  @doc """
  Setup helper that registers and logs in users.

      setup :register_and_log_in_user

  It stores an updated connection and a registered user in the
  test context.
  """
  def register_and_log_in_user(%{conn: conn}) do
    user = Red.AccountsFixtures.user_fixture()
    %{conn: log_in_user(conn, user), user: user}
  end
end
