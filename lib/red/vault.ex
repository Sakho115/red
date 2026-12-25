defmodule Red.Vault do
  @moduledoc """
  The Vault context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Vault.File

  def list_files do
    Repo.all(File)
  end

  @doc """
  Subscribes to the vault PubSub topic.
  """
  def subscribe do
    Phoenix.PubSub.subscribe(Red.PubSub, "vault")
  end

  defp broadcast({:ok, file}, event) do
    Phoenix.PubSub.broadcast(Red.PubSub, "vault", {__MODULE__, event, file})
    {:ok, file}
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  @doc """
  Returns the list of files for a specific channel.
  """
  def list_files_by_channel(channel_id) do
    from(f in File, where: f.channel_id == ^channel_id, order_by: [desc: f.inserted_at])
    |> Repo.all()
  end

  @doc """
  Returns the list of files for a specific user, based on their project memberships.
  """
  def list_files_for_user(user_id) do
    from(f in File,
      join: m in Red.Projects.ProjectMember,
      on: m.project_id == f.project_id,
      where: m.user_id == ^user_id,
      order_by: [desc: f.inserted_at]
    )
    |> Repo.all()
  end

  @doc """
  Gets a single file.

  Raises `Ecto.NoResultsError` if the File does not exist.

  ## Examples

      iex> get_file!(123)
      %File{}

      iex> get_file!(456)
      ** (Ecto.NoResultsError)

  """
  def get_file!(id), do: Repo.get!(File, id)

  @doc """
  Gets a single file, returning `nil` if not found.
  """
  def get_file(id), do: Repo.get(File, id)

  @doc """
  Computes total bytes stored by a user.
  """
  def user_storage_used(user_id) do
    from(f in File, where: f.uploader_id == ^user_id, select: coalesce(sum(f.size), 0))
    |> Repo.one()
  end

  @doc """
  Validates upload size, extension allowlist, and user storage quota.
  """
  @allowed_extensions ~w(.png .jpg .jpeg .gif .webp .svg .pdf .txt .md .json .csv .zip .ex .exs .js .ts .py .rs .go .stl .step .kicad_pcb)
  def validate_upload(user_id, filename, size_bytes)
      when is_binary(filename) and is_integer(size_bytes) do
    cfg = Application.get_env(:red, :uploads, [])
    max_file = Keyword.get(cfg, :max_file_size_bytes, 10_485_760)
    quota = Keyword.get(cfg, :user_quota_bytes, 104_857_600)
    ext = filename |> Path.extname() |> String.downcase()
    used = user_storage_used(user_id)

    cond do
      size_bytes <= 0 -> {:error, :empty_file}
      size_bytes > max_file -> {:error, :file_too_large}
      ext not in @allowed_extensions -> {:error, :unsupported_extension}
      used + size_bytes > quota -> {:error, :quota_exceeded}
      true -> :ok
    end
  end

  @doc """
  Enqueues an IPFS pinning job for a **public** file only.
  Refuses private files to protect user privacy.
  """
  def enqueue_ipfs_pin(%File{visibility: "private"}), do: {:error, :private_file_cannot_be_pinned}

  def enqueue_ipfs_pin(%File{} = file) do
    case Red.Ghost.ipfs_status() do
      %{configured?: false} ->
        update_file(file, %{
          ipfs_pin_status: "unconfigured",
          pin_error: "IPFS provider not configured"
        })

        {:error, :ipfs_not_configured}

      %{configured?: true} ->
        {:ok, _} = update_file(file, %{ipfs_pin_status: "pending", pin_error: nil})

        %{"target" => "file", "id" => file.id}
        |> Red.Workers.IpfsPinWorker.new()
        |> Oban.insert()
    end
  end

  @doc """
  Gets a single file by its IPFS CID.
  """
  def get_file_by_cid(cid) do
    from(f in File, where: f.cid == ^cid)
    |> Repo.one()
  end

  @doc """
  Creates a file.

  ## Examples

      iex> create_file(%{field: value})
      {:ok, %File{}}

      iex> create_file(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_file(attrs) do
    %File{}
    |> File.changeset(attrs)
    |> Repo.insert()
    |> broadcast(:file_created)
  end

  @doc """
  Updates a file.

  ## Examples

      iex> update_file(file, %{field: new_value})
      {:ok, %File{}}

      iex> update_file(file, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_file(%File{} = file, attrs) do
    file
    |> File.changeset(attrs)
    |> Repo.update()
    |> broadcast(:file_updated)
  end

  @doc """
  Deletes a file.

  ## Examples

      iex> delete_file(file)
      {:ok, %File{}}

      iex> delete_file(file)
      {:error, %Ecto.Changeset{}}

  """
  def delete_file(%File{} = file) do
    Repo.delete(file)
    |> broadcast(:file_deleted)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking file changes.

  ## Examples

      iex> change_file(file)
      %Ecto.Changeset{data: %File{}}

  """
  def change_file(%File{} = file, attrs \\ %{}) do
    File.changeset(file, attrs)
  end

  alias Red.Vault.FileVersion

  @doc """
  Returns the list of file_versions.

  ## Examples

      iex> list_file_versions()
      [%FileVersion{}, ...]

  """
  def list_file_versions do
    Repo.all(FileVersion)
  end

  @doc """
  Gets a single file_version.

  Raises `Ecto.NoResultsError` if the File version does not exist.

  ## Examples

      iex> get_file_version!(123)
      %FileVersion{}

      iex> get_file_version!(456)
      ** (Ecto.NoResultsError)

  """
  def get_file_version!(id), do: Repo.get!(FileVersion, id)

  @doc """
  Creates a file_version.

  ## Examples

      iex> create_file_version(%{field: value})
      {:ok, %FileVersion{}}

      iex> create_file_version(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_file_version(attrs) do
    %FileVersion{}
    |> FileVersion.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a file_version.

  ## Examples

      iex> update_file_version(file_version, %{field: new_value})
      {:ok, %FileVersion{}}

      iex> update_file_version(file_version, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_file_version(%FileVersion{} = file_version, attrs) do
    file_version
    |> FileVersion.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a file_version.

  ## Examples

      iex> delete_file_version(file_version)
      {:ok, %FileVersion{}}

      iex> delete_file_version(file_version)
      {:error, %Ecto.Changeset{}}

  """
  def delete_file_version(%FileVersion{} = file_version) do
    Repo.delete(file_version)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking file_version changes.

  ## Examples

      iex> change_file_version(file_version)
      %Ecto.Changeset{data: %FileVersion{}}

  """
  def change_file_version(%FileVersion{} = file_version, attrs \\ %{}) do
    FileVersion.changeset(file_version, attrs)
  end
end
