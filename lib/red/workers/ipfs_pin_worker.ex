defmodule Red.Workers.IpfsPinWorker do
  @moduledoc """
  Oban worker for pinning public posts or vault files to the configured IPFS provider.
  Refuses to pin private vault files and honestly records `:unconfigured` or `:failed`
  status when no IPFS provider is configured or the upstream request fails.
  """
  use Oban.Worker, queue: :events, max_attempts: 5

  alias Red.Ghost.StorageBridge
  alias Red.Repo
  alias Red.Social.Post
  alias Red.Vault.File, as: VaultFile

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"target" => "post", "id" => post_id}}) do
    case Repo.get(Post, post_id) do
      nil ->
        {:discard, :post_not_found}

      %Post{visibility: "private"} ->
        {:discard, :private_content_not_pinned}

      %Post{} = post ->
        payload = %{
          "type" => "red_post",
          "id" => post.id,
          "author_id" => post.user_id,
          "body" => post.body,
          "post_type" => post.post_type,
          "created_at" => DateTime.to_iso8601(post.inserted_at)
        }

        case StorageBridge.pin_content(payload,
               filename: "post-#{post.id}.json",
               visibility: :public
             ) do
          {:ok, %{cid: cid}} ->
            post
            |> Ecto.Changeset.change(%{ipfs_cid: cid, ipfs_pin_status: "pinned"})
            |> Repo.update()

            :ok

          {:error, :ipfs_not_configured} ->
            post
            |> Ecto.Changeset.change(%{ipfs_pin_status: "unconfigured"})
            |> Repo.update()

            {:discard, :ipfs_not_configured}

          {:error, reason} ->
            post
            |> Ecto.Changeset.change(%{ipfs_pin_status: "failed"})
            |> Repo.update()

            {:error, reason}
        end
    end
  end

  def perform(%Oban.Job{args: %{"target" => "file", "id" => file_id}}) do
    case Repo.get(VaultFile, file_id) do
      nil ->
        {:discard, :file_not_found}

      %VaultFile{visibility: "private"} ->
        {:discard, :private_content_not_pinned}

      %VaultFile{} = file ->
        case File.read(file.storage_path) do
          {:ok, binary} ->
            case StorageBridge.pin_content(binary, filename: file.filename, visibility: :public) do
              {:ok, %{cid: cid, sha256: sha256}} ->
                file
                |> Ecto.Changeset.change(%{
                  cid: cid,
                  sha256: sha256,
                  ipfs_pin_status: "pinned",
                  pin_error: nil
                })
                |> Repo.update()

                :ok

              {:error, :ipfs_not_configured} ->
                file
                |> Ecto.Changeset.change(%{
                  ipfs_pin_status: "unconfigured",
                  pin_error: "IPFS provider not configured"
                })
                |> Repo.update()

                {:discard, :ipfs_not_configured}

              {:error, reason} ->
                file
                |> Ecto.Changeset.change(%{
                  ipfs_pin_status: "failed",
                  pin_error: inspect(reason)
                })
                |> Repo.update()

                {:error, reason}
            end

          {:error, reason} ->
            file
            |> Ecto.Changeset.change(%{
              ipfs_pin_status: "failed",
              pin_error: "Local file read error: #{inspect(reason)}"
            })
            |> Repo.update()

            {:discard, reason}
        end
    end
  end
end
