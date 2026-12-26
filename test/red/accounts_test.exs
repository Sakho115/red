defmodule Red.AccountsTest do
  @moduledoc false
  use Red.DataCase, async: true
  alias Red.AccountsFixtures
  alias Red.Accounts
  alias Red.Accounts.User
  alias Red.Accounts.UserKey
  alias Red.Accounts.UserToken

  describe "list/1" do
    setup do
      users =
        Stream.repeatedly(fn -> AccountsFixtures.user_fixture() end)
        |> Enum.take(10)

      %{users: users}
    end

    test "returns list of users without preloads", %{users: users} do
      user_list = Accounts.list()
      user_ids = Enum.map(user_list, & &1.id)
      refute Enum.empty?(user_list)

      for user <- user_list do
        assert %User{} = user
        refute Ecto.assoc_loaded?(user.keys)
        refute Ecto.assoc_loaded?(user.tokens)
      end

      for user <- users do
        assert user.id in user_ids
      end
    end

    test "returns list of users with preloads", %{users: users} do
      user_list = Accounts.list([:keys, :tokens])
      user_ids = Enum.map(user_list, & &1.id)
      refute Enum.empty?(user_list)

      for user <- user_list do
        assert %User{} = user
        assert Ecto.assoc_loaded?(user.keys)
        assert Ecto.assoc_loaded?(user.tokens)
        assert Enum.all?(user.keys, &is_struct(&1, UserKey))
        assert Enum.all?(user.tokens, &is_struct(&1, UserToken))
      end

      for user <- users do
        assert user.id in user_ids
      end
    end
  end

  describe "create/1" do
    test "returns error with invalid params" do
      assert {:error, changeset} = Accounts.create(%{})
      assert %Ecto.Changeset{valid?: false, errors: errors} = changeset
      assert {"can't be blank", _} = errors[:email]
    end

    test "returns error with existing email" do
      attrs = AccountsFixtures.valid_user_attrs()
      {:ok, _user} = Accounts.create(attrs)
      {:error, changeset} = Accounts.create(attrs)
      assert %Ecto.Changeset{valid?: false, errors: errors} = changeset
      assert {"has already been taken", _} = errors[:email]
    end

    test "returns success with valid params" do
      attrs = AccountsFixtures.valid_user_attrs()
      assert {:ok, user} = Accounts.create(attrs)
      assert %User{} = user
      assert user.email == attrs.email
    end
  end

  describe "get/2" do
    setup do
      %{user: AccountsFixtures.user_fixture()}
    end

    test "returns error with invalid id" do
      invalid_id = Ecto.ULID.generate()
      assert {:error, :not_found} = Accounts.get(invalid_id)
    end

    test "returns success with valid id", %{user: user} do
      assert {:ok, found_user} = Accounts.get(user.id)
      assert found_user.id == user.id
      assert found_user.email == user.email
      refute Ecto.assoc_loaded?(found_user.keys)
      refute Ecto.assoc_loaded?(found_user.tokens)
    end

    test "returns success with preloads", %{user: user} do
      assert {:ok, found_user} = Accounts.get(user.id, [:keys, :tokens])
      assert found_user.id == user.id
      assert found_user.email == user.email
      assert Ecto.assoc_loaded?(found_user.keys)
      assert Ecto.assoc_loaded?(found_user.tokens)
    end
  end

  describe "update/2" do
    setup do
      %{user: AccountsFixtures.user_fixture()}
    end

    test "returns error with invalid params", %{user: user} do
      assert {:error, changeset} = Accounts.update(user, %{email: "bad email"})
      assert %Ecto.Changeset{valid?: false, errors: errors} = changeset
      assert {"has invalid format", _} = errors[:email]
    end

    test "returns success with valid params", %{user: user} do
      attrs = AccountsFixtures.valid_user_attrs()
      assert {:ok, updated_user} = Accounts.update(user, attrs)
      assert updated_user.id == user.id
      assert updated_user.email == attrs.email
    end
  end

  describe "delete/1" do
    setup do
      %{user: AccountsFixtures.user_fixture()}
    end

    test "returns error with invalid user" do
      invalid_id = Ecto.ULID.generate()
      assert_raise Ecto.StaleEntryError, fn -> Accounts.delete(%User{id: invalid_id}) end
    end

    test "returns success with valid user", %{user: user} do
      assert {:ok, deleted_user} = Accounts.delete(user)
      assert deleted_user.id == user.id
      assert deleted_user.email == user.email
    end
  end

  describe "password authentication, resets, magic links, and suspension" do
    test "register_with_password/1 validates password strength and hashes securely" do
      assert {:error, cs} =
               Accounts.register_with_password(%{
                 email: "weak@example.com",
                 username: "weakuser1",
                 password: "short"
               })

      assert errors_on(cs)[:password] != []

      assert {:ok, user} =
               Accounts.register_with_password(%{
                 email: "ada.lovelace+dev@example.com",
                 username: "ada_lovelace",
                 password: "Password123"
               })

      assert user.password_hash
      refute user.password_hash =~ "Password123"

      assert {:ok, authed} =
               Accounts.authenticate_by_email_and_password(
                 "ADA.LOVELACE+DEV@example.com",
                 "Password123"
               )

      assert authed.id == user.id

      assert {:error, :invalid_credentials} =
               Accounts.authenticate_by_email_and_password(user.email, "WrongPass123")

      assert {:error, :invalid_credentials} =
               Accounts.authenticate_by_email_and_password("nobody@example.com", "WrongPass123")
    end

    test "create_or_get_user/1 sanitizes email local parts for valid default usernames" do
      assert {:ok, user} = Accounts.create_or_get_user("jane.doe+test@example.com")
      assert Regex.match?(~r/^[a-zA-Z0-9_]{3,20}$/, user.username)
    end

    test "verify_user_magic_link/1 consumes token after first use" do
      user = AccountsFixtures.user_fixture()
      {:ok, token} = Accounts.generate_user_magic_link(user)

      assert {:ok, found} = Accounts.verify_user_magic_link(token)
      assert found.id == user.id
      assert {:error, :invalid_or_expired} = Accounts.verify_user_magic_link(token)
    end

    test "reset_user_password/2 resets password and revokes existing sessions" do
      user = AccountsFixtures.user_fixture()
      {:ok, session} = Accounts.create_token(%{user_id: user.id, type: :session})
      {:ok, reset_token} = Accounts.create_password_reset_token(user)

      assert {:ok, ^user} = Accounts.verify_password_reset_token(reset_token)

      assert {:ok, updated} =
               Accounts.reset_user_password(reset_token, %{password: "NewSecret99"})

      assert {:ok, _} = Accounts.authenticate_by_email_and_password(updated.email, "NewSecret99")
      assert {:error, :invalid_or_expired} = Accounts.verify_password_reset_token(reset_token)
      assert {:error, :not_found} = Accounts.get_by_token(session.value, :session)
    end

    test "set_user_suspension/3 suspends account and invalidates sessions" do
      user = AccountsFixtures.user_fixture()
      {:ok, session} = Accounts.create_token(%{user_id: user.id, type: :session})

      assert {:ok, suspended} = Accounts.set_user_suspension(user, true, "Spam violation")
      assert suspended.suspended_at
      assert {:error, :not_found} = Accounts.get_by_token(session.value, :session)
      assert {:error, :suspended} = Accounts.create_or_get_user(user.email)
    end
  end

  describe "skill endorsements and achievements" do
    test "endorses peer skills and forbids self-endorsement" do
      dev = AccountsFixtures.user_fixture()
      peer = AccountsFixtures.user_fixture()

      assert {:error, cs} = Accounts.endorse_skill(dev.id, dev.id, "Elixir")
      assert "cannot endorse your own skill" in errors_on(cs)[:endorser_id]

      assert {:ok, _} = Accounts.endorse_skill(peer.id, dev.id, "Elixir")
      assert [%{skill: "Elixir", count: 1}] = Accounts.list_skill_endorsements(dev.id)

      assert {:ok, badge} =
               Red.Oracle.award_achievement(dev.id, %{
                 slug: "first_ship",
                 title: "First Release",
                 description: "Published an engineering project"
               })

      assert [%{id: badge_id}] = Red.Oracle.list_user_achievements(dev.id)
      assert badge_id == badge.id
    end
  end
end
