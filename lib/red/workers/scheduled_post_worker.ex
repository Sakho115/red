defmodule Red.Workers.ScheduledPostWorker do
  @moduledoc """
  Oban worker that publishes a scheduled post once its scheduled timestamp arrives.
  """
  use Oban.Worker, queue: :events, max_attempts: 3

  alias Red.Repo
  alias Red.Social.Post
  alias Red.Social.Timeline

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"post_id" => post_id}}) do
    case Repo.get(Post, post_id) do
      nil ->
        {:discard, :post_not_found}

      %Post{status: "scheduled", deleted_at: nil, scheduled_for: %DateTime{} = at} = post ->
        now = DateTime.utc_now()

        if DateTime.compare(at, now) == :gt do
          {:snooze, max(DateTime.diff(at, now, :second), 1)}
        else
          Timeline.publish_scheduled_post(post)
        end

      %Post{status: "scheduled", deleted_at: nil} = post ->
        Timeline.publish_scheduled_post(post)

      %Post{} ->
        :ok
    end
  end
end
