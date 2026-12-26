defmodule RedWeb.ThreadLive.Index do
  @moduledoc """
  Technical Discussions, Q&A Threads, and Developer Knowledge Sharing LiveView.

  Supports searching, category/tag/type filtering, threaded replies, code blocks,
  author-restricted accepted answer selection, upvotes, bookmarks, and reporting.
  """
  use RedWeb, :live_view

  alias Red.Social.{Comment, Discussions, Thread, Timeline}
  alias RedWeb.DesignSystem

  @impl true
  def mount(_params, session, socket) do
    action = Map.get(session, "nested_action", :threads)
    params = Map.get(session, "nested_params", %{})
    {:ok, user} = Red.Accounts.get(session["current_user_id"])

    socket =
      socket
      |> assign(:current_user, user)
      |> assign(:live_action, action)
      |> assign(:show_modal, false)
      |> assign(:show_thread, false)
      |> assign(:filters, %{
        "search" => "",
        "type" => "all",
        "category" => "",
        "tag" => "",
        "solved_only" => "false",
        "bookmarked_only" => "false"
      })
      |> assign(:threads, [])
      |> assign(:thread, nil)
      |> assign(:voted_thread_ids, Discussions.voted_thread_ids(user.id))
      |> assign(:bookmarked_thread_ids, Discussions.bookmarked_thread_ids(user.id))
      |> assign(:voted_comment_ids, Discussions.voted_comment_ids(user.id))
      |> assign(:comment_form, to_form(Comment.changeset(%Comment{}, %{})))
      |> assign(:replying_to_id, nil)
      |> assign(:show_report_form, false)
      |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
      |> apply_action(action, params)

    {:ok, socket, layout: false}
  end

  defp apply_action(socket, :threads, _params) do
    threads = load_filtered_threads(socket.assigns.current_user.id, socket.assigns.filters)

    socket
    |> assign(:page_title, "Listing Threads")
    |> assign(:show_modal, false)
    |> assign(:show_thread, false)
    |> assign(:threads, threads)
  end

  defp apply_action(socket, :threads_new, params) do
    project_id = Map.get(params, "project_id")
    thread = %Thread{project_id: project_id, author_id: socket.assigns.current_user.id}

    socket
    |> assign(:page_title, "New Thread")
    |> assign(:show_modal, true)
    |> assign(:show_thread, false)
    |> assign(:thread, thread)
    |> assign(:form, to_form(Discussions.change_thread(thread)))
  end

  defp apply_action(socket, :threads_edit, %{"id" => id}) do
    user = socket.assigns.current_user
    thread = Discussions.get_thread!(id)

    if Discussions.can_manage_thread?(thread, user) do
      socket
      |> assign(:page_title, "Edit Thread")
      |> assign(:show_modal, true)
      |> assign(:show_thread, false)
      |> assign(:thread, thread)
      |> assign(:form, to_form(Discussions.change_thread(thread)))
    else
      socket
      |> put_flash(:error, "Only the author or project editor can edit this discussion.")
      |> push_navigate(to: ~p"/threads")
    end
  end

  defp apply_action(socket, :threads_show, %{"id" => id}) do
    thread = Discussions.get_thread_detail!(id)

    socket
    |> assign(:page_title, "Show Thread")
    |> assign(:show_modal, false)
    |> assign(:show_thread, true)
    |> assign(:thread, thread)
  end

  defp load_filtered_threads(user_id, filters) do
    Discussions.list_threads_filtered(
      search: filters["search"],
      type: filters["type"],
      category: filters["category"],
      tag: filters["tag"],
      solved_only: filters["solved_only"] == "true",
      bookmarked_by: if(filters["bookmarked_only"] == "true", do: user_id, else: nil)
    )
  end

  @impl true
  def handle_event("filter_threads", %{"filters" => filter_params}, socket) do
    merged = Map.merge(socket.assigns.filters, filter_params)
    threads = load_filtered_threads(socket.assigns.current_user.id, merged)
    {:noreply, socket |> assign(:filters, merged) |> assign(:threads, threads)}
  end

  def handle_event("validate", %{"thread" => thread_params}, socket) do
    changeset =
      (socket.assigns.thread || %Thread{})
      |> Discussions.change_thread(thread_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, form: to_form(changeset))}
  end

  def handle_event("save", %{"thread" => thread_params}, socket) do
    save_thread(socket, socket.assigns.live_action, thread_params)
  end

  def handle_event("delete", %{"id" => id}, socket) do
    thread = Discussions.get_thread!(id)

    case Discussions.delete_thread_authorized(thread, socket.assigns.current_user) do
      {:ok, _} ->
        threads = load_filtered_threads(socket.assigns.current_user.id, socket.assigns.filters)
        {:noreply, socket |> assign(:threads, threads) |> put_flash(:info, "Thread deleted.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, "You are not authorized to delete this thread.")}
    end
  end

  def handle_event("toggle_thread_vote", %{"id" => id}, socket) do
    user = socket.assigns.current_user
    {:ok, _} = Discussions.toggle_thread_vote(id, user.id)
    socket = refresh_thread_view_and_lists(socket, user.id)
    {:noreply, assign(socket, :voted_thread_ids, Discussions.voted_thread_ids(user.id))}
  end

  def handle_event("toggle_thread_bookmark", %{"id" => id}, socket) do
    user = socket.assigns.current_user
    {:ok, _} = Discussions.toggle_thread_bookmark(id, user.id)
    socket = refresh_thread_view_and_lists(socket, user.id)
    {:noreply, assign(socket, :bookmarked_thread_ids, Discussions.bookmarked_thread_ids(user.id))}
  end

  def handle_event("add_comment", %{"comment" => comment_params}, socket) do
    thread = socket.assigns.thread
    user = socket.assigns.current_user

    case Discussions.create_thread_comment_authorized(thread.id, user, comment_params) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:thread, Discussions.get_thread_detail!(thread.id))
         |> assign(:comment_form, to_form(Comment.changeset(%Comment{}, %{})))
         |> assign(:replying_to_id, nil)
         |> put_flash(:info, "Answer posted.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :comment_form, to_form(changeset))}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not post reply.")}
    end
  end

  def handle_event("open_reply", %{"id" => comment_id}, socket) do
    {:noreply, assign(socket, :replying_to_id, comment_id)}
  end

  def handle_event("cancel_reply", _params, socket) do
    {:noreply, assign(socket, :replying_to_id, nil)}
  end

  def handle_event("accept_answer", %{"id" => comment_id}, socket) do
    user = socket.assigns.current_user

    case Discussions.mark_as_solution_authorized(comment_id, user) do
      {:ok, _} ->
        thread = Discussions.get_thread_detail!(socket.assigns.thread.id)

        {:noreply,
         socket
         |> assign(:thread, thread)
         |> put_flash(:info, "Accepted answer marked as solution.")}

      {:error, _} ->
        {:noreply,
         put_flash(socket, :error, "Only the thread author or moderator can accept an answer.")}
    end
  end

  def handle_event("toggle_comment_vote", %{"id" => comment_id}, socket) do
    user = socket.assigns.current_user
    {:ok, _} = Discussions.toggle_comment_vote(comment_id, user.id)

    {:noreply,
     socket
     |> assign(:thread, Discussions.get_thread_detail!(socket.assigns.thread.id))
     |> assign(:voted_comment_ids, Discussions.voted_comment_ids(user.id))}
  end

  def handle_event("toggle_report_form", _params, socket) do
    {:noreply, assign(socket, :show_report_form, !socket.assigns.show_report_form)}
  end

  def handle_event("report_thread", %{"report" => %{"reason" => reason}}, socket) do
    thread = socket.assigns.thread
    user = socket.assigns.current_user

    case Timeline.create_report(%{
           reporter_id: user.id,
           target_type: "thread",
           target_id: thread.id,
           reason: reason
         }) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:show_report_form, false)
         |> assign(:report_form, to_form(%{"reason" => ""}, as: :report))
         |> put_flash(:info, "Thread reported to moderators.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Please provide a reason for reporting.")}
    end
  end

  defp refresh_thread_view_and_lists(socket, user_id) do
    socket =
      if socket.assigns.thread && socket.assigns.thread.id do
        assign(socket, :thread, Discussions.get_thread_detail!(socket.assigns.thread.id))
      else
        socket
      end

    assign(socket, :threads, load_filtered_threads(user_id, socket.assigns.filters))
  end

  defp save_thread(socket, :threads_edit, thread_params) do
    case Discussions.update_thread_authorized(
           socket.assigns.thread,
           socket.assigns.current_user,
           thread_params
         ) do
      {:ok, _thread} ->
        {:noreply,
         socket
         |> put_flash(:info, "Thread updated successfully")
         |> push_navigate(to: ~p"/threads")}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> put_flash(:error, "You are not authorized to edit this discussion.")
         |> push_navigate(to: ~p"/threads")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_thread(socket, :threads_new, thread_params) do
    thread_params =
      thread_params
      |> Map.put("author_id", socket.assigns.current_user.id)
      |> maybe_put_project_id(socket.assigns.thread && socket.assigns.thread.project_id)

    case Discussions.create_thread(thread_params) do
      {:ok, _thread} ->
        {:noreply,
         socket
         |> put_flash(:info, "Thread created successfully")
         |> push_navigate(to: ~p"/threads")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp maybe_put_project_id(%{"project_id" => pid} = params, _) when is_binary(pid) and pid != "",
    do: params

  defp maybe_put_project_id(params, pid) when is_binary(pid) and pid != "",
    do: Map.put(params, "project_id", pid)

  defp maybe_put_project_id(params, _), do: params

  defp can_accept_solution?(thread, user) do
    thread.author_id == user.id or user.role in ["admin", "moderator"] or
      (not is_nil(thread.project_id) and
         Red.Projects.RBAC.can?(thread.project_id, user.id, "admin"))
  end

  defp csv_value(list) when is_list(list), do: Enum.join(list, ", ")
  defp csv_value(str) when is_binary(str), do: str
  defp csv_value(_), do: ""

  @impl true
  def render(assigns) do
    ~H"""
    <div class="h-full flex flex-col bg-[var(--color-bg)] text-[var(--color-text)] relative overflow-hidden">
      <%= if @show_thread do %>
        <div class="flex-1 overflow-y-auto p-6">
          <div class="max-w-4xl mx-auto space-y-6">
            <div>
              <.link
                navigate={~p"/threads"}
                class="text-xs font-medium text-[var(--color-text-muted)] hover:text-[var(--color-primary)]"
              >
                &larr; Back to threads
              </.link>
            </div>

            <article class="red-surface rounded-2xl p-6 space-y-4">
              <div class="flex flex-wrap items-start justify-between gap-3">
                <div class="space-y-1.5">
                  <div class="flex flex-wrap items-center gap-2">
                    <DesignSystem.pill_badge tone="primary">{@thread.type}</DesignSystem.pill_badge>
                    <DesignSystem.pill_badge>c/{@thread.category}</DesignSystem.pill_badge>
                    <%= if @thread.accepted_comment_id do %>
                      <DesignSystem.pill_badge tone="success">Solved</DesignSystem.pill_badge>
                    <% end %>
                    <%= for tag <- @thread.tags || [] do %>
                      <DesignSystem.pill_badge tone="accent">#{tag}</DesignSystem.pill_badge>
                    <% end %>
                  </div>
                  <h1 class="text-2xl font-bold tracking-tight">Show Thread: {@thread.title}</h1>
                  <p class="text-xs text-[var(--color-text-subtle)]">
                    <strong>Category:</strong> {@thread.category}
                    <%= if @thread.author do %>
                      · by @{@thread.author.username}
                    <% end %>
                  </p>
                </div>

                <div class="flex flex-wrap items-center gap-2">
                  <button
                    type="button"
                    id="upvote-thread-btn"
                    phx-click="toggle_thread_vote"
                    phx-value-id={@thread.id}
                    class={[
                      "px-3 py-1.5 text-xs font-medium rounded-lg border cursor-pointer",
                      if(MapSet.member?(@voted_thread_ids, @thread.id),
                        do: "red-btn-primary",
                        else: "red-btn-secondary"
                      )
                    ]}
                  >
                    Helpful ({@thread.upvotes_count})
                  </button>

                  <button
                    type="button"
                    id="bookmark-thread-btn"
                    phx-click="toggle_thread_bookmark"
                    phx-value-id={@thread.id}
                    class="red-btn-secondary px-3 py-1.5 text-xs cursor-pointer"
                  >
                    {if MapSet.member?(@bookmarked_thread_ids, @thread.id),
                      do: "Bookmarked",
                      else: "Bookmark"}
                  </button>

                  <%= if Discussions.can_manage_thread?(@thread, @current_user) do %>
                    <.link
                      navigate={~p"/threads/#{@thread.id}/edit"}
                      class="red-btn-secondary px-3 py-1.5 text-xs font-medium"
                    >
                      Edit
                    </.link>
                  <% end %>

                  <button
                    type="button"
                    phx-click="toggle_report_form"
                    class="text-xs text-[var(--color-text-subtle)] hover:text-[var(--color-danger)] px-2 py-1.5 cursor-pointer"
                  >
                    Report
                  </button>
                </div>
              </div>

              <%= if @show_report_form do %>
                <.form
                  for={@report_form}
                  id="report-thread-form"
                  phx-submit="report_thread"
                  class="flex gap-2 bg-[var(--color-surface-alt)] p-3 rounded-lg border border-[var(--color-border)]"
                >
                  <input
                    type="text"
                    name="report[reason]"
                    placeholder="Reason for reporting this discussion..."
                    class="red-input text-xs py-1.5 px-3 flex-1"
                  />
                  <button type="submit" class="red-btn-primary px-3 py-1.5 text-xs cursor-pointer">
                    Submit Report
                  </button>
                </.form>
              <% end %>

              <p class="text-sm text-[var(--color-text)] leading-relaxed whitespace-pre-wrap">
                {@thread.content}
              </p>

              <%= if is_binary(@thread.code_snippet) and String.trim(@thread.code_snippet) != "" do %>
                <div class="rounded-xl border border-[var(--color-border)] bg-[var(--color-surface-alt)] overflow-hidden">
                  <div class="px-3 py-1.5 border-b border-[var(--color-border)] text-[11px] font-mono text-[var(--color-text-subtle)]">
                    {@thread.code_language || "code"}
                  </div>
                  <pre
                    phx-no-curly-interpolation
                    class="p-3 text-xs font-mono overflow-x-auto text-[var(--color-text)]"
                  ><code><%= @thread.code_snippet %></code></pre>
                </div>
              <% end %>
            </article>

            <section class="red-surface rounded-2xl p-6 space-y-5">
              <h2 class="text-base font-semibold">
                Answers & Replies ({length(@thread.comments || [])})
              </h2>

              <.form
                for={@comment_form}
                id="thread-comment-form"
                phx-submit="add_comment"
                class="space-y-3 bg-[var(--color-surface-alt)] p-4 rounded-xl border border-[var(--color-border)]"
              >
                <.input
                  field={@comment_form[:content]}
                  type="textarea"
                  label="Post an answer or technical explanation"
                  placeholder="Write a clear answer or code walkthrough..."
                />
                <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <.input
                    field={@comment_form[:code_language]}
                    type="text"
                    placeholder="Language (e.g. elixir)"
                  />
                  <div class="sm:col-span-2">
                    <.input
                      field={@comment_form[:code_snippet]}
                      type="text"
                      placeholder="Optional code example..."
                    />
                  </div>
                </div>
                <div class="flex justify-end">
                  <button type="submit" class="red-btn-primary px-4 py-2 text-xs cursor-pointer">
                    Post Answer
                  </button>
                </div>
              </.form>

              <%= if (@thread.comments || []) == [] do %>
                <p class="text-xs text-[var(--color-text-subtle)]">
                  No answers yet. Share what worked for you!
                </p>
              <% else %>
                <div class="space-y-4">
                  <%= for comment <- @thread.comments do %>
                    <div
                      id={"thread-comment-#{comment.id}"}
                      class={[
                        "rounded-xl p-4 border space-y-3",
                        if(comment.is_solution,
                          do: "border-[var(--color-success)] bg-[var(--color-success-soft)]",
                          else: "border-[var(--color-border)] bg-[var(--color-surface)]"
                        )
                      ]}
                    >
                      <div class="flex flex-wrap items-center justify-between gap-2 text-xs">
                        <div class="flex items-center gap-2">
                          <span class="font-semibold">
                            @{comment.author && comment.author.username}
                          </span>
                          <%= if comment.is_solution do %>
                            <DesignSystem.pill_badge tone="success">
                              Accepted Answer
                            </DesignSystem.pill_badge>
                          <% end %>
                        </div>

                        <div class="flex items-center gap-2">
                          <button
                            type="button"
                            phx-click="toggle_comment_vote"
                            phx-value-id={comment.id}
                            class={[
                              "px-2.5 py-1 rounded border text-xs cursor-pointer",
                              if(MapSet.member?(@voted_comment_ids, comment.id),
                                do: "red-btn-primary",
                                else: "red-btn-secondary"
                              )
                            ]}
                          >
                            Helpful ({comment.upvotes_count})
                          </button>

                          <%= if can_accept_solution?(@thread, @current_user) and not comment.is_solution do %>
                            <button
                              type="button"
                              id={"accept-answer-#{comment.id}"}
                              phx-click="accept_answer"
                              phx-value-id={comment.id}
                              class="red-btn-primary px-2.5 py-1 text-xs cursor-pointer"
                            >
                              Accept Answer
                            </button>
                          <% end %>

                          <button
                            type="button"
                            phx-click="open_reply"
                            phx-value-id={comment.id}
                            class="text-[var(--color-text-muted)] hover:text-[var(--color-primary)] cursor-pointer"
                          >
                            Reply
                          </button>
                        </div>
                      </div>

                      <p class="text-sm whitespace-pre-wrap">{comment.content}</p>

                      <%= if is_binary(comment.code_snippet) and String.trim(comment.code_snippet) != "" do %>
                        <pre
                          phx-no-curly-interpolation
                          class="p-2.5 rounded-lg bg-[var(--color-surface-alt)] border border-[var(--color-border)] text-xs font-mono overflow-x-auto"
                        ><code><%= comment.code_snippet %></code></pre>
                      <% end %>

                      <%= if @replying_to_id == comment.id do %>
                        <.form
                          for={@comment_form}
                          id={"reply-form-#{comment.id}"}
                          phx-submit="add_comment"
                          class="pl-4 border-l-2 border-[var(--color-primary)] space-y-2"
                        >
                          <input type="hidden" name="comment[parent_id]" value={comment.id} />
                          <input
                            type="text"
                            name="comment[content]"
                            placeholder="Write a threaded reply..."
                            class="red-input text-xs py-1.5 px-3 w-full"
                          />
                          <div class="flex gap-2">
                            <button
                              type="submit"
                              class="red-btn-primary px-3 py-1 text-xs cursor-pointer"
                            >
                              Send Reply
                            </button>
                            <button
                              type="button"
                              phx-click="cancel_reply"
                              class="red-btn-secondary px-3 py-1 text-xs cursor-pointer"
                            >
                              Cancel
                            </button>
                          </div>
                        </.form>
                      <% end %>

                      <%= if (comment.replies || []) != [] do %>
                        <div class="pl-4 border-l-2 border-[var(--color-border)] space-y-2 pt-1">
                          <%= for reply <- comment.replies do %>
                            <div class="text-xs bg-[var(--color-surface-alt)] rounded-lg p-2.5">
                              <span class="font-semibold">
                                @{reply.author && reply.author.username}:
                              </span>
                              <span class="text-[var(--color-text-muted)] ml-1">
                                {reply.content}
                              </span>
                            </div>
                          <% end %>
                        </div>
                      <% end %>
                    </div>
                  <% end %>
                </div>
              <% end %>
            </section>
          </div>
        </div>
      <% else %>
        <div class="p-6 border-b border-[var(--color-border)] flex flex-wrap items-center justify-between gap-4 shrink-0 bg-[var(--color-surface)]">
          <div>
            <h2 class="text-2xl font-bold tracking-tight">Listing Threads</h2>
            <p class="text-[var(--color-text-muted)] text-sm mt-1">
              Technical Q&A, architecture discussions, and reusable developer tutorials.
            </p>
          </div>
          <.link
            navigate={~p"/threads/new"}
            class="red-btn-primary px-4 py-2 text-sm inline-flex items-center gap-1.5"
          >
            <.icon name="hero-plus" class="w-4 h-4" /> New Thread
          </.link>
        </div>

        <form
          id="thread-filters-form"
          phx-change="filter_threads"
          phx-submit="filter_threads"
          class="px-6 py-3 bg-[var(--color-surface-alt)] border-b border-[var(--color-border)] flex flex-wrap items-center gap-2.5"
        >
          <input
            type="search"
            name="filters[search]"
            value={@filters["search"]}
            placeholder="Search questions, tutorials, topics..."
            class="red-input text-xs py-1.5 px-3 w-52 sm:w-64"
          />
          <select name="filters[type]" class="red-input text-xs py-1.5 px-2.5">
            <option value="all" selected={@filters["type"] == "all"}>All formats</option>
            <%= for t <- Thread.types() do %>
              <option value={t} selected={@filters["type"] == t}>{t}</option>
            <% end %>
          </select>
          <input
            type="text"
            name="filters[category]"
            value={@filters["category"]}
            placeholder="Category (e.g. elixir)"
            class="red-input text-xs py-1.5 px-2.5 w-36"
          />
          <input
            type="text"
            name="filters[tag]"
            value={@filters["tag"]}
            placeholder="Tag filter"
            class="red-input text-xs py-1.5 px-2.5 w-28"
          />
          <label class="inline-flex items-center gap-1.5 text-xs text-[var(--color-text-muted)] cursor-pointer">
            <input type="hidden" name="filters[solved_only]" value="false" />
            <input
              type="checkbox"
              name="filters[solved_only]"
              value="true"
              checked={@filters["solved_only"] == "true"}
            />
            <span>Solved only</span>
          </label>
          <label class="inline-flex items-center gap-1.5 text-xs text-[var(--color-text-muted)] cursor-pointer">
            <input type="hidden" name="filters[bookmarked_only]" value="false" />
            <input
              type="checkbox"
              name="filters[bookmarked_only]"
              value="true"
              checked={@filters["bookmarked_only"] == "true"}
            />
            <span>Bookmarked</span>
          </label>
        </form>

        <div class="flex-1 overflow-y-auto p-6">
          <div class="max-w-4xl mx-auto flex flex-col gap-4">
            <%= if @threads == [] do %>
              <DesignSystem.empty_state
                icon="hero-chat-bubble-left-right"
                title="No technical discussions match"
                description="Ask a question, share a tutorial, or document an engineering lesson."
              />
            <% else %>
              <%= for thread <- @threads do %>
                <div
                  id={"threads-#{thread.id}"}
                  class="red-surface p-5 rounded-xl hover:border-[var(--color-primary)] transition-colors space-y-2.5"
                >
                  <div class="flex flex-wrap items-center justify-between gap-2 text-xs">
                    <div class="flex flex-wrap items-center gap-2">
                      <DesignSystem.pill_badge tone="primary">{thread.type}</DesignSystem.pill_badge>
                      <span class="font-medium text-[var(--color-primary)]">c/{thread.category}</span>
                      <%= if thread.accepted_comment_id do %>
                        <DesignSystem.pill_badge tone="success">Solved</DesignSystem.pill_badge>
                      <% end %>
                    </div>
                    <span class="text-[var(--color-text-subtle)]">
                      {thread.upvotes_count} helpful · {length(thread.comments || [])} answers
                    </span>
                  </div>

                  <.link
                    navigate={~p"/threads/#{thread.id}"}
                    class="text-lg font-bold hover:text-[var(--color-primary)] transition-colors block"
                  >
                    {thread.title}
                  </.link>

                  <p class="text-sm text-[var(--color-text-muted)] line-clamp-2 leading-relaxed">
                    {thread.content}
                  </p>

                  <div class="flex flex-wrap items-center justify-between gap-3 pt-2 text-xs text-[var(--color-text-subtle)]">
                    <div class="flex flex-wrap gap-1.5">
                      <%= for tag <- Enum.take(thread.tags || [], 4) do %>
                        <DesignSystem.pill_badge>#{tag}</DesignSystem.pill_badge>
                      <% end %>
                    </div>

                    <%= if Discussions.can_manage_thread?(thread, @current_user) do %>
                      <div class="flex items-center gap-3 font-medium">
                        <.link
                          navigate={~p"/threads/#{thread.id}/edit"}
                          class="hover:text-[var(--color-text)]"
                        >
                          Edit
                        </.link>
                        <button
                          phx-click="delete"
                          phx-value-id={thread.id}
                          data-confirm="Are you sure?"
                          class="hover:text-[var(--color-danger)] cursor-pointer"
                        >
                          Delete
                        </button>
                      </div>
                    <% end %>
                  </div>
                </div>
              <% end %>
            <% end %>
          </div>
        </div>
      <% end %>

      <%= if @show_modal do %>
        <div class="fixed inset-0 bg-black/60 z-50 flex items-center justify-center p-4 overflow-y-auto">
          <div class="red-surface rounded-2xl max-w-xl w-full p-6 shadow-2xl relative my-8">
            <.link
              navigate={~p"/threads"}
              class="absolute top-4 right-4 text-[var(--color-text-subtle)] hover:text-[var(--color-text)]"
            >
              <.icon name="hero-x-mark" class="w-5 h-5" />
            </.link>

            <h3 class="text-xl font-bold mb-4">{@page_title}</h3>

            <.form for={@form} id="thread-form" phx-change="validate" phx-submit="save">
              <div class="flex flex-col gap-3">
                <.input type="hidden" field={@form[:project_id]} />
                <.input field={@form[:title]} type="text" label="Title" />
                <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <.input field={@form[:category]} type="text" label="Category" />
                  <.input
                    field={@form[:type]}
                    type="select"
                    label="Format"
                    options={Thread.types()}
                  />
                </div>
                <.input
                  field={@form[:tags]}
                  type="text"
                  label="Tags (comma separated)"
                  value={csv_value(@form[:tags].value)}
                />
                <.input field={@form[:content]} type="textarea" label="Content" />
                <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <.input field={@form[:code_language]} type="text" label="Code language (optional)" />
                  <div class="sm:col-span-2">
                    <.input
                      field={@form[:code_snippet]}
                      type="textarea"
                      label="Code snippet (optional)"
                    />
                  </div>
                </div>

                <div class="flex justify-end gap-2 mt-4">
                  <.link navigate={~p"/threads"} class="red-btn-secondary px-4 py-2 text-sm">
                    Cancel
                  </.link>
                  <button
                    type="submit"
                    class="red-btn-primary px-5 py-2 text-sm cursor-pointer"
                    phx-disable-with="Saving..."
                  >
                    Save
                  </button>
                </div>
              </div>
            </.form>
          </div>
        </div>
      <% end %>
    </div>
    """
  end
end
