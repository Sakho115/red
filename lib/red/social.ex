defmodule Red.Social do
  @moduledoc """
  The Social context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Social.Follow
  alias Red.Social.Friendship
  alias Red.Accounts.User

  @doc """
  Returns the list of follows.
  """
  def list_follows do
    Repo.all(Follow)
  end

  @doc """
  Follows a user.
  """
  def follow_user(follower_id, following_id) do
    case create_follow(%{follower_id: follower_id, following_id: following_id}) do
      {:ok, follow} ->
        if follower = Repo.get(User, follower_id) do
          _ =
            Red.Notifications.notify_for_event(following_id, :follow, %{
              actor_id: follower_id,
              title: "@#{follower.username} followed you",
              body: "Check out their developer profile and latest posts.",
              link: "/u/#{follower.username}",
              dedup_key: "follow:#{follower_id}"
            })
        end

        {:ok, follow}

      error ->
        error
    end
  end

  def create_follow(attrs) do
    %Follow{}
    |> Follow.changeset(attrs)
    |> Repo.insert()
  end

  def get_follow!(id), do: Repo.get!(Follow, id)

  def update_follow(%Follow{} = follow, attrs) do
    follow
    |> Follow.changeset(attrs)
    |> Repo.update()
  end

  def delete_follow(%Follow{} = follow) do
    Repo.delete(follow)
  end

  def change_follow(%Follow{} = follow, attrs \\ %{}) do
    Follow.changeset(follow, attrs)
  end

  def create_friendship(attrs) do
    %Friendship{}
    |> Friendship.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Unfollows a user.
  """
  def unfollow_user(follower_id, following_id) do
    {count, _} =
      from(f in Follow, where: f.follower_id == ^follower_id and f.following_id == ^following_id)
      |> Repo.delete_all()

    if count > 0 do
      {:ok, :deleted}
    else
      {:error, :not_found}
    end
  end

  @doc """
  Checks if a user is following another user.
  """
  def following?(follower_id, following_id) do
    Repo.exists?(
      from(f in Follow, where: f.follower_id == ^follower_id and f.following_id == ^following_id)
    )
  end

  def list_friendships(user_id, status) do
    from(f in Friendship,
      where: f.user_id == ^user_id and f.status == ^status,
      preload: [:friend],
      order_by: [asc: f.inserted_at]
    )
    |> Repo.all()
  end

  def send_friend_request(user_id, target_username) do
    target_user = Repo.get_by(User, username: target_username)

    cond do
      is_nil(target_user) ->
        {:error, :user_not_found}

      target_user.id == user_id ->
        {:error, :cannot_friend_self}

      # Check for existing relationship
      Repo.exists?(
        from(f in Friendship, where: f.user_id == ^user_id and f.friend_id == ^target_user.id)
      ) ->
        {:error, :already_exists}

      true ->
        Repo.transaction(fn ->
          # Entry for User A (Sender)
          f1_changeset =
            %Friendship{}
            |> Friendship.changeset(%{
              user_id: user_id,
              friend_id: target_user.id,
              status: :pending_sent
            })

          # Entry for User B (Receiver)
          f2_changeset =
            %Friendship{}
            |> Friendship.changeset(%{
              user_id: target_user.id,
              friend_id: user_id,
              status: :pending_received
            })

          with {:ok, f1} <- Repo.insert(f1_changeset),
               {:ok, f2} <- Repo.insert(f2_changeset) do
            broadcast_friendship_change(f1, :request_sent)
            broadcast_friendship_change(f2, :request_received)

            if sender = Repo.get(User, user_id) do
              _ =
                Red.Notifications.notify_for_event(target_user.id, :friend_request, %{
                  actor_id: user_id,
                  title: "@#{sender.username} sent a friend request",
                  body: "Visit their profile to connect.",
                  link: "/u/#{sender.username}",
                  dedup_key: "friend_req:#{user_id}"
                })
            end

            f1
          else
            {:error, reason} -> Repo.rollback(reason)
          end
        end)
    end
  end

  def accept_friendship(user_id, friend_id) do
    Repo.transaction(fn ->
      # Update entry for User A (Receiver who is accepting)
      f1 =
        Repo.get_by(Friendship,
          user_id: user_id,
          friend_id: friend_id,
          status: :pending_received
        )

      # Update entry for User B (Sender who is being accepted)
      f2 = Repo.get_by(Friendship, user_id: friend_id, friend_id: user_id, status: :pending_sent)

      case {f1, f2} do
        {%Friendship{}, %Friendship{}} ->
          {:ok, f1} = f1 |> Friendship.changeset(%{status: :friends}) |> Repo.update()
          {:ok, f2} = f2 |> Friendship.changeset(%{status: :friends}) |> Repo.update()

          broadcast_friendship_change(f1, :request_accepted)
          broadcast_friendship_change(f2, :request_accepted)

          if acceptor = Repo.get(User, user_id) do
            _ =
              Red.Notifications.notify_for_event(friend_id, :friend_request_accepted, %{
                actor_id: user_id,
                title: "@#{acceptor.username} accepted your friend request",
                body: "You are now connected.",
                link: "/u/#{acceptor.username}",
                dedup_key: "friend_accept:#{user_id}"
              })
          end

          :ok

        _ ->
          Repo.rollback(:not_found)
      end
    end)
  end

  def remove_friendship(user_id, friend_id) do
    Repo.transaction(fn ->
      Repo.delete_all(
        from(f in Friendship, where: f.user_id == ^user_id and f.friend_id == ^friend_id)
      )

      Repo.delete_all(
        from(f in Friendship, where: f.user_id == ^friend_id and f.friend_id == ^user_id)
      )

      broadcast_friendship_change(%{user_id: user_id}, :removed)
      broadcast_friendship_change(%{user_id: friend_id}, :removed)
    end)
  end

  @doc """
  Returns a list of users who are friends with both user_a and user_b.
  """
  def get_mutual_friends(user_a_id, user_b_id) do
    query =
      from u in User,
        join: f1 in Friendship,
        on: f1.friend_id == u.id,
        join: f2 in Friendship,
        on: f2.friend_id == u.id,
        where: f1.user_id == ^user_a_id and f1.status == :friends,
        where: f2.user_id == ^user_b_id and f2.status == :friends,
        select: u

    Repo.all(query)
  end

  defp broadcast_friendship_change(friendship, event) do
    Phoenix.PubSub.broadcast(
      Red.PubSub,
      "friendships:#{friendship.user_id}",
      {__MODULE__, event, friendship}
    )
  end

  def count_followers(user_id) do
    from(f in Follow, where: f.following_id == ^user_id) |> Repo.aggregate(:count)
  end

  def count_following(user_id) do
    from(f in Follow, where: f.follower_id == ^user_id) |> Repo.aggregate(:count)
  end

  def block_user(blocker_id, blocked_id) when blocker_id != blocked_id do
    %Red.Social.UserBlock{}
    |> Red.Social.UserBlock.changeset(%{blocker_id: blocker_id, blocked_id: blocked_id})
    |> Repo.insert(on_conflict: :nothing)
  end

  def unblock_user(blocker_id, blocked_id) do
    from(b in Red.Social.UserBlock,
      where: b.blocker_id == ^blocker_id and b.blocked_id == ^blocked_id
    )
    |> Repo.delete_all()

    :ok
  end

  def list_blocked_users(user_id) do
    from(b in Red.Social.UserBlock, where: b.blocker_id == ^user_id, preload: [:blocked])
    |> Repo.all()
  end

  @doc """
  Returns true if either user has blocked the other.
  """
  def blocked_between?(nil, _), do: false
  def blocked_between?(_, nil), do: false

  def blocked_between?(user_a_id, user_b_id) do
    Repo.exists?(
      from b in Red.Social.UserBlock,
        where:
          (b.blocker_id == ^user_a_id and b.blocked_id == ^user_b_id) or
            (b.blocker_id == ^user_b_id and b.blocked_id == ^user_a_id)
    )
  end

  def mute_user(muter_id, muted_id) when muter_id != muted_id do
    %Red.Social.UserMute{}
    |> Red.Social.UserMute.changeset(%{muter_id: muter_id, muted_id: muted_id})
    |> Repo.insert(on_conflict: :nothing)
  end

  def unmute_user(muter_id, muted_id) do
    from(m in Red.Social.UserMute,
      where: m.muter_id == ^muter_id and m.muted_id == ^muted_id
    )
    |> Repo.delete_all()

    :ok
  end

  def list_muted_users(user_id) do
    from(m in Red.Social.UserMute, where: m.muter_id == ^user_id, preload: [:muted])
    |> Repo.all()
  end
end
