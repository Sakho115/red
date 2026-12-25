defmodule Red.Vault.ThumbnailWorker do
  @moduledoc """
  Oban worker for generating thumbnails for uploaded files.

  When no image processing backend is configured, records an honest
  `:thumbnail_skipped` log instead of simulating success.
  """
  use Oban.Worker, queue: :default, max_attempts: 3
  require Logger
  alias Red.Vault

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"file_id" => file_id}}) do
    case Vault.get_file(file_id) do
      %Vault.File{} = file ->
        Logger.info(
          "[Vault.ThumbnailWorker] No image processor configured; skipping thumbnail for #{file.id} (#{file.mime_type})"
        )

        :ok

      nil ->
        {:error, :file_not_found}
    end
  end
end
