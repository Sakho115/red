defmodule Red.MessagingTest do
  use Red.DataCase

  alias Red.Messaging

  describe "channels" do
    alias Red.Communities.Channel

    import Red.MessagingFixtures

    @invalid_attrs %{name: nil}

    test "list_channels/0 returns all channels" do
      channel = channel_fixture()
      channels = Messaging.list_channels()
      assert Enum.any?(channels, &(&1.id == channel.id))
    end

    test "get_channel!/1 returns the channel with given id" do
      channel = channel_fixture()
      assert Messaging.get_channel!(channel.id) == channel
    end

    test "create_channel/1 with valid data creates a channel" do
      category = Red.CommunitiesFixtures.category_fixture()

      valid_attrs = %{
        name: "some name",
        server_id: category.server_id,
        category_id: category.id,
        type: :general_chat
      }

      assert {:ok, %Channel{} = channel} = Messaging.create_channel(valid_attrs)
      assert channel.name == "some name"
    end

    test "create_channel/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Messaging.create_channel(@invalid_attrs)
    end

    test "update_channel/2 with valid data updates the channel" do
      channel = channel_fixture()
      update_attrs = %{name: "some updated name"}

      assert {:ok, %Channel{} = channel} = Messaging.update_channel(channel, update_attrs)
      assert channel.name == "some updated name"
    end

    test "update_channel/2 with invalid data returns error changeset" do
      channel = channel_fixture()
      assert {:error, %Ecto.Changeset{}} = Messaging.update_channel(channel, @invalid_attrs)
      assert channel == Messaging.get_channel!(channel.id)
    end

    test "delete_channel/1 deletes the channel" do
      channel = channel_fixture()
      assert {:ok, %Channel{}} = Messaging.delete_channel(channel)
      assert_raise Ecto.NoResultsError, fn -> Messaging.get_channel!(channel.id) end
    end

    test "change_channel/1 returns a channel changeset" do
      channel = channel_fixture()
      assert %Ecto.Changeset{} = Messaging.change_channel(channel)
    end
  end

  describe "messages" do
    alias Red.Messaging.Message

    import Red.MessagingFixtures

    @invalid_attrs %{content: nil}

    test "list_messages/0 returns all messages" do
      message = message_fixture()
      messages = Messaging.list_messages()
      assert Enum.any?(messages, &(&1.id == message.id))
    end

    test "get_message!/1 returns the message with given id" do
      message = message_fixture()
      fetched = Messaging.get_message!(message.id)
      assert fetched.id == message.id
      assert fetched.content == message.content
    end

    test "create_message/1 with valid data creates a message" do
      channel = channel_fixture()
      user = Red.AccountsFixtures.user_fixture()
      valid_attrs = %{content: "some content", channel_id: channel.id, user_id: user.id}

      assert {:ok, %Message{} = message} = Messaging.create_message(valid_attrs)
      assert message.content == "some content"
    end

    test "create_message/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Messaging.create_message(@invalid_attrs)
    end

    test "update_message/2 with valid data updates the message" do
      message = message_fixture()
      update_attrs = %{content: "some updated content"}

      assert {:ok, %Message{} = message} = Messaging.update_message(message, update_attrs)
      assert message.content == "some updated content"
    end

    test "update_message/2 with invalid data returns error changeset" do
      message = message_fixture()
      assert {:error, %Ecto.Changeset{}} = Messaging.update_message(message, @invalid_attrs)
      fetched = Messaging.get_message!(message.id)
      assert fetched.id == message.id
      assert fetched.content == message.content
    end

    test "delete_message/1 deletes the message" do
      message = message_fixture()
      assert {:ok, %Message{}} = Messaging.delete_message(message)
      assert_raise Ecto.NoResultsError, fn -> Messaging.get_message!(message.id) end
    end

    test "change_message/1 returns a message changeset" do
      message = message_fixture()
      assert %Ecto.Changeset{} = Messaging.change_message(message)
    end

    test "enforces channel access, announcement write locks, and edit/delete authz" do
      owner = Red.AccountsFixtures.user_fixture()
      member = Red.AccountsFixtures.user_fixture()
      outsider = Red.AccountsFixtures.user_fixture()

      {:ok, server} =
        Red.Communities.create_server(%{name: "Secure Org", visibility: "private"}, owner.id)

      {:ok, _} =
        Red.Communities.create_server_member(%{
          server_id: server.id,
          user_id: member.id,
          role: "member"
        })

      {_srv, categories} = Red.Communities.get_server_tree(server.id)
      all_ch = Enum.flat_map(categories, & &1.channels)
      announcements = Enum.find(all_ch, &(&1.name == "announcements"))
      general = Enum.find(all_ch, &(&1.name == "general"))

      assert {:error, :unauthorized} =
               Messaging.create_message_authorized(general.id, outsider, %{"content" => "Sneak"})

      assert {:error, :unauthorized} =
               Messaging.create_message_authorized(announcements.id, member, %{
                 "content" => "No mod"
               })

      assert {:ok, mod_post} =
               Messaging.create_message_authorized(announcements.id, owner, %{
                 "content" => "Release 1.0"
               })

      assert {:ok, msg} =
               Messaging.create_message_authorized(general.id, member, %{
                 "content" => "Hello team"
               })

      assert {:error, :unauthorized} =
               Messaging.update_message_authorized(msg.id, owner.id, %{content: "Tampered"})

      assert {:ok, edited} =
               Messaging.update_message_authorized(msg.id, member.id, %{content: "Updated hello"})

      assert edited.edited_at

      assert {:error, :unauthorized} = Messaging.delete_message_authorized(mod_post.id, member)
      assert {:ok, _} = Messaging.toggle_pin_message(mod_post.id, owner)
      assert [%{id: pinned_id}] = Messaging.list_pinned_messages(announcements.id)
      assert pinned_id == mod_post.id

      assert [%{id: hit_id}] = Messaging.search_channel_messages(general.id, "Updated")
      assert hit_id == msg.id
    end
  end
end
