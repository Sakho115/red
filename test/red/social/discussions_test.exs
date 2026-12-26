defmodule Red.Social.DiscussionsTest do
  use Red.DataCase

  alias Red.Social.Discussions

  describe "threads" do
    alias Red.Social.Thread

    import Red.Social.DiscussionsFixtures

    @invalid_attrs %{title: nil, category: nil, content: nil}

    test "list_threads/0 returns all threads" do
      thread = thread_fixture()
      assert Discussions.list_threads() == [thread]
    end

    test "get_thread!/1 returns the thread with given id" do
      thread = thread_fixture()
      assert Discussions.get_thread!(thread.id) == thread
    end

    test "create_thread/1 with valid data creates a thread" do
      project = Red.ProjectsFixtures.project_fixture()
      user = Red.AccountsFixtures.user_fixture()

      valid_attrs = %{
        title: "some title",
        category: "some category",
        content: "some content",
        project_id: project.id,
        author_id: user.id
      }

      assert {:ok, %Thread{} = thread} = Discussions.create_thread(valid_attrs)
      assert thread.title == "some title"
      assert thread.category == "some category"
      assert thread.content == "some content"
    end

    test "create_thread/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Discussions.create_thread(@invalid_attrs)
    end

    test "update_thread/2 with valid data updates the thread" do
      thread = thread_fixture()

      update_attrs = %{
        title: "some updated title",
        category: "some updated category",
        content: "some updated content"
      }

      assert {:ok, %Thread{} = thread} = Discussions.update_thread(thread, update_attrs)
      assert thread.title == "some updated title"
      assert thread.category == "some updated category"
      assert thread.content == "some updated content"
    end

    test "update_thread/2 with invalid data returns error changeset" do
      thread = thread_fixture()
      assert {:error, %Ecto.Changeset{}} = Discussions.update_thread(thread, @invalid_attrs)
      assert thread == Discussions.get_thread!(thread.id)
    end

    test "delete_thread/1 deletes the thread" do
      thread = thread_fixture()
      assert {:ok, %Thread{}} = Discussions.delete_thread(thread)
      assert_raise Ecto.NoResultsError, fn -> Discussions.get_thread!(thread.id) end
    end

    test "change_thread/1 returns a thread changeset" do
      thread = thread_fixture()
      assert %Ecto.Changeset{} = Discussions.change_thread(thread)
    end
  end

  describe "comments" do
    alias Red.Social.Comment

    import Red.Social.DiscussionsFixtures

    @invalid_attrs %{content: nil}

    test "list_comments/0 returns all comments" do
      comment = comment_fixture()
      assert Discussions.list_comments() == [comment]
    end

    test "get_comment!/1 returns the comment with given id" do
      comment = comment_fixture()
      assert Discussions.get_comment!(comment.id) == comment
    end

    test "create_comment/1 with valid data creates a comment" do
      valid_attrs = %{content: "some content"}

      assert {:ok, %Comment{} = comment} = Discussions.create_comment(valid_attrs)
      assert comment.content == "some content"
    end

    test "create_comment/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Discussions.create_comment(@invalid_attrs)
    end

    test "update_comment/2 with valid data updates the comment" do
      comment = comment_fixture()
      update_attrs = %{content: "some updated content"}

      assert {:ok, %Comment{} = comment} = Discussions.update_comment(comment, update_attrs)
      assert comment.content == "some updated content"
    end

    test "update_comment/2 with invalid data returns error changeset" do
      comment = comment_fixture()
      assert {:error, %Ecto.Changeset{}} = Discussions.update_comment(comment, @invalid_attrs)
      assert comment == Discussions.get_comment!(comment.id)
    end

    test "delete_comment/1 deletes the comment" do
      comment = comment_fixture()
      assert {:ok, %Comment{}} = Discussions.delete_comment(comment)
      assert_raise Ecto.NoResultsError, fn -> Discussions.get_comment!(comment.id) end
    end

    test "change_comment/1 returns a comment changeset" do
      comment = comment_fixture()
      assert %Ecto.Changeset{} = Discussions.change_comment(comment)
    end
  end

  describe "Q&A workflows, replies, votes, and authorization" do
    import Red.AccountsFixtures
    import Red.Social.DiscussionsFixtures

    test "enforces author authorization, threaded replies, votes, and answer acceptance" do
      author = user_fixture()
      helper = user_fixture()
      outsider = user_fixture()

      thread =
        thread_fixture(
          author_id: author.id,
          type: "question",
          category: "elixir",
          tags: ["ecto", "liveview"],
          title: "How to stream updates cleanly?"
        )

      assert {:error, :unauthorized} =
               Discussions.update_thread_authorized(thread, outsider, %{title: "Hijack"})

      assert {:error, :unauthorized} = Discussions.delete_thread_authorized(thread, outsider)

      assert {:ok, answer} =
               Discussions.create_thread_comment_authorized(thread.id, helper, %{
                 "content" => "Use stream_insert/3 alongside PubSub."
               })

      assert {:ok, reply} =
               Discussions.create_thread_comment_authorized(thread.id, author, %{
                 "parent_id" => answer.id,
                 "content" => "Thanks, that worked!"
               })

      assert reply.parent_id == answer.id

      assert {:error, :unauthorized} =
               Discussions.mark_as_solution_authorized(answer.id, helper)

      assert {:ok, accepted} = Discussions.mark_as_solution_authorized(answer.id, author)
      assert accepted.is_solution

      updated_thread = Discussions.get_thread_detail!(thread.id)
      assert updated_thread.accepted_comment_id == answer.id

      {:ok, :upvoted} = Discussions.toggle_thread_vote(thread.id, helper.id)
      {:ok, :upvoted} = Discussions.toggle_comment_vote(answer.id, author.id)
      {:ok, :bookmarked} = Discussions.toggle_thread_bookmark(thread.id, outsider.id)

      assert length(Discussions.list_threads_filtered(solved_only: true, tag: "ecto")) == 1

      assert length(Discussions.list_threads_filtered(bookmarked_by: outsider.id)) == 1
    end
  end
end
