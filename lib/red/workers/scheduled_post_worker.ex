defmodule Red.Workers.ScheduledPostWorker do
  @moduledoc """
  Oban worker that publishes a scheduled post once its scheduled timestamp arrives.
  """
  use Oban.Worker, queue: :events, max_attempts: 3

  alias Red.Repo
  alias Red.Social.Post

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"post_id" => post_id}}) do
    case Repo.get(Post, post_id) do
      nil ->
        {:discard, :post_not_found}

      %Post{status: "scheduled", deleted_at: nil} = post ->
        case post
             |> Ecto.Changeset.change(%{status: "published"})
             |> Repo.update() do
          {:ok, published} ->
            preloaded = Repo.preload(published, :user)
            Phoenix.PubSub.broadcast(Red.PubSub, "posts", {:post_created, preloaded})
            Red.Cache.invalidate_prefix("timeline_global_")
            :ok

          {:error, reason} ->
            {:error, reason}
        end

      %Post{} ->
        :ok
    end
  end
end
