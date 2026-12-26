defmodule Red.Social.TimelineTest do
  use Red.DataCase

  alias Red.Social.Timeline

  describe "posts" do
    alias Red.Social.Post

    import Red.Social.TimelineFixtures

    @invalid_attrs %{body: nil, code_snippet: nil, github_url: nil}

    test "list_posts/0 returns all posts" do
      post = post_fixture() |> Red.Repo.preload(:user)
      assert Timeline.list_posts() == [post]
    end

    test "get_post!/1 returns the post with given id" do
      post = post_fixture()
      assert Timeline.get_post!(post.id) == post
    end

    test "create_post/1 with valid data creates a post" do
      user = Red.AccountsFixtures.user_fixture()

      valid_attrs = %{
        body: "some body",
        code_snippet: "some code_snippet",
        github_url: "some github_url",
        user_id: user.id
      }

      assert {:ok, %Post{} = post} = Timeline.create_post(valid_attrs)
      assert post.body == "some body"
      assert post.code_snippet == "some code_snippet"
      assert post.github_url == "some github_url"
    end

    test "create_post/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Timeline.create_post(@invalid_attrs)
    end

    test "update_post/2 with valid data updates the post" do
      post = post_fixture()

      update_attrs = %{
        body: "some updated body",
        code_snippet: "some updated code_snippet",
        github_url: "some updated github_url"
      }

      assert {:ok, %Post{} = post} = Timeline.update_post(post, update_attrs)
      assert post.body == "some updated body"
      assert post.code_snippet == "some updated code_snippet"
      assert post.github_url == "some updated github_url"
    end

    test "update_post/2 with invalid data returns error changeset" do
      post = post_fixture()
      assert {:error, %Ecto.Changeset{}} = Timeline.update_post(post, @invalid_attrs)
      assert post == Timeline.get_post!(post.id)
    end

    test "delete_post/1 deletes the post" do
      post = post_fixture()
      assert {:ok, %Post{}} = Timeline.delete_post(post)
      assert_raise Ecto.NoResultsError, fn -> Timeline.get_post!(post.id) end
    end

    test "change_post/1 returns a post changeset" do
      post = post_fixture()
      assert %Ecto.Changeset{} = Timeline.change_post(post)
    end

    test "list_feed_posts/1 returns own posts and followed users' posts" do
      user = Red.AccountsFixtures.user_fixture()
      other_user = Red.AccountsFixtures.user_fixture()
      followed_user = Red.AccountsFixtures.user_fixture()

      own_post = post_fixture(%{user_id: user.id})
      _other_post = post_fixture(%{user_id: other_user.id})
      followed_post = post_fixture(%{user_id: followed_user.id})

      Red.Social.follow_user(user.id, followed_user.id)

      feed_posts = Timeline.list_feed_posts(user.id)

      assert length(feed_posts) == 2
      # The posts can be returned in any order if inserted_at is same precision
      feed_post_ids = Enum.map(feed_posts, & &1.id) |> MapSet.new()
      assert feed_post_ids == MapSet.new([followed_post.id, own_post.id])
    end

    test "nested comments enforce max depth 3, soft deletion, and mentions" do
      author = Red.AccountsFixtures.user_fixture()
      commenter = Red.AccountsFixtures.user_fixture(%{username: "reply_dev"})
      mentioned = Red.AccountsFixtures.user_fixture(%{username: "pinged_dev"})
      post = post_fixture(%{user_id: author.id, body: "Root post"})

      assert {:ok, c1} =
               Timeline.create_post_comment(%{
                 post_id: post.id,
                 user_id: commenter.id,
                 body: "Level 1 @pinged_dev"
               })

      assert {:ok, c2} =
               Timeline.create_post_comment(%{
                 post_id: post.id,
                 user_id: author.id,
                 parent_id: c1.id,
                 body: "Level 2 reply"
               })

      assert {:ok, c3} =
               Timeline.create_post_comment(%{
                 post_id: post.id,
                 user_id: commenter.id,
                 parent_id: c2.id,
                 body: "Level 3 reply"
               })

      assert {:error, :max_reply_depth} =
               Timeline.create_post_comment(%{
                 post_id: post.id,
                 user_id: author.id,
                 parent_id: c3.id,
                 body: "Level 4 blocked"
               })

      assert Timeline.get_post!(post.id).comments_count == 3

      assert Enum.any?(
               Red.Notifications.list_notifications(mentioned.id),
               &(&1.type == "mention")
             )

      assert {:error, :unauthorized} =
               Timeline.delete_post_comment(c2.id, Red.AccountsFixtures.user_fixture())

      assert {:ok, _} = Timeline.delete_post_comment(c3.id, commenter)
      assert Timeline.get_post!(post.id).comments_count == 2
    end

    test "polls validate options, prevent duplicate votes, and compute tallies" do
      author = Red.AccountsFixtures.user_fixture()
      voter = Red.AccountsFixtures.user_fixture()

      {:ok, poll} =
        Timeline.create_post(%{
          user_id: author.id,
          post_type: "poll",
          body: "Favorite backend stack?",
          poll_options: ["Elixir/Phoenix", "Rust/Axum", "Go"]
        })

      assert {:ok, _} = Timeline.vote_poll(poll.id, voter.id, 0)
      assert {:error, _} = Timeline.vote_poll(poll.id, voter.id, 1)

      results = Timeline.poll_results(Timeline.get_post!(poll.id), voter.id)
      assert results.total == 1
      assert results.viewer_vote == 0
      assert hd(results.options).percent == 100
    end

    test "drafts, scheduled posts, visibility gates, reposts, and author edit authz" do
      author = Red.AccountsFixtures.user_fixture()
      follower = Red.AccountsFixtures.user_fixture()
      stranger = Red.AccountsFixtures.user_fixture()
      Red.Social.follow_user(follower.id, author.id)

      {:ok, followers_post} =
        Timeline.create_post(%{
          user_id: author.id,
          body: "Followers update #elixir",
          visibility: "followers",
          status: "published"
        })

      assert {:error, :forbidden} = Timeline.get_post_for_viewer(followers_post.id, stranger.id)
      assert {:ok, _} = Timeline.get_post_for_viewer(followers_post.id, follower.id)

      {:ok, scheduled} =
        Timeline.create_post(%{
          user_id: author.id,
          body: "Scheduled launch post",
          status: "scheduled",
          scheduled_for: DateTime.add(DateTime.utc_now(), 300, :second)
        })

      assert Timeline.list_tab_feed(stranger.id, :latest) == []
      assert [%{id: draft_id}] = Timeline.list_user_drafts(author.id)
      assert draft_id == scheduled.id

      past_at = DateTime.utc_now(:second) |> DateTime.add(-5, :second)

      scheduled
      |> Ecto.Changeset.change(%{scheduled_for: past_at})
      |> Red.Repo.update!()

      assert :ok =
               Red.Workers.ScheduledPostWorker.perform(%Oban.Job{
                 args: %{"post_id" => scheduled.id}
               })

      assert {:ok, published} = Timeline.get_post_for_viewer(scheduled.id, stranger.id)
      assert published.status == "published"

      assert {:error, :unauthorized} =
               Timeline.update_post_authorized(published, stranger.id, %{body: "Tampered"})

      assert {:error, :unauthorized} =
               Timeline.delete_post_authorized(published, stranger)

      assert {:ok, _repost} = Timeline.repost_post(stranger.id, published.id)
      assert {:error, :already_reposted} = Timeline.repost_post(stranger.id, published.id)
      assert Timeline.get_post!(published.id).reposts_count == 1
    end

    test "interests feed and hide_post filtering work accurately" do
      interested =
        Red.AccountsFixtures.user_fixture(%{
          interests: ["Elixir"],
          skills: ["LiveView"]
        })

      other = Red.AccountsFixtures.user_fixture()

      match_post = post_fixture(%{user_id: other.id, body: "Building with #elixir and OTP"})
      non_match = post_fixture(%{user_id: other.id, body: "Rust macro guide #rust"})

      ids =
        Timeline.list_tab_feed(interested.id, :interests)
        |> Enum.map(& &1.id)

      assert match_post.id in ids
      refute non_match.id in ids

      {:ok, _} = Timeline.hide_post(match_post.id, interested.id)
      refute match_post.id in Enum.map(Timeline.list_tab_feed(interested.id, :latest), & &1.id)
    end
  end
end
