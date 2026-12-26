defmodule Red.VaultTest do
  use Red.DataCase

  alias Red.Vault

  describe "files" do
    alias Red.Vault.File

    import Red.VaultFixtures

    @invalid_attrs %{size: nil, filename: nil, storage_path: nil, mime_type: nil}

    test "list_files/0 returns all files" do
      file = file_fixture()
      assert Vault.list_files() == [file]
    end

    test "get_file!/1 returns the file with given id" do
      file = file_fixture()
      assert Vault.get_file!(file.id) == file
    end

    test "create_file/1 with valid data creates a file" do
      project = Red.ProjectsFixtures.project_fixture()
      user = Red.AccountsFixtures.user_fixture()

      valid_attrs = %{
        size: 42,
        filename: "some filename",
        storage_path: "some storage_path",
        mime_type: "some mime_type",
        project_id: project.id,
        uploader_id: user.id
      }

      assert {:ok, %File{} = file} = Vault.create_file(valid_attrs)
      assert file.size == 42
      assert file.filename == "some filename"
      assert file.storage_path == "some storage_path"
      assert file.mime_type == "some mime_type"
    end

    test "create_file/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Vault.create_file(@invalid_attrs)
    end

    test "update_file/2 with valid data updates the file" do
      file = file_fixture()

      update_attrs = %{
        size: 43,
        filename: "some updated filename",
        storage_path: "some updated storage_path",
        mime_type: "some updated mime_type"
      }

      assert {:ok, %File{} = file} = Vault.update_file(file, update_attrs)
      assert file.size == 43
      assert file.filename == "some updated filename"
      assert file.storage_path == "some updated storage_path"
      assert file.mime_type == "some updated mime_type"
    end

    test "update_file/2 with invalid data returns error changeset" do
      file = file_fixture()
      assert {:error, %Ecto.Changeset{}} = Vault.update_file(file, @invalid_attrs)
      assert file == Vault.get_file!(file.id)
    end

    test "delete_file/1 deletes the file" do
      file = file_fixture()
      assert {:ok, %File{}} = Vault.delete_file(file)
      assert_raise Ecto.NoResultsError, fn -> Vault.get_file!(file.id) end
    end

    test "change_file/1 returns a file changeset" do
      file = file_fixture()
      assert %Ecto.Changeset{} = Vault.change_file(file)
    end
  end

  describe "file_versions" do
    alias Red.Vault.FileVersion

    import Red.VaultFixtures

    @invalid_attrs %{version_number: nil, storage_path: nil}

    test "list_file_versions/0 returns all file_versions" do
      file_version = file_version_fixture()
      assert Vault.list_file_versions() == [file_version]
    end

    test "get_file_version!/1 returns the file_version with given id" do
      file_version = file_version_fixture()
      assert Vault.get_file_version!(file_version.id) == file_version
    end

    test "create_file_version/1 with valid data creates a file_version" do
      valid_attrs = %{version_number: 42, storage_path: "some storage_path"}

      assert {:ok, %FileVersion{} = file_version} = Vault.create_file_version(valid_attrs)
      assert file_version.version_number == 42
      assert file_version.storage_path == "some storage_path"
    end

    test "create_file_version/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Vault.create_file_version(@invalid_attrs)
    end

    test "update_file_version/2 with valid data updates the file_version" do
      file_version = file_version_fixture()
      update_attrs = %{version_number: 43, storage_path: "some updated storage_path"}

      assert {:ok, %FileVersion{} = file_version} =
               Vault.update_file_version(file_version, update_attrs)

      assert file_version.version_number == 43
      assert file_version.storage_path == "some updated storage_path"
    end

    test "update_file_version/2 with invalid data returns error changeset" do
      file_version = file_version_fixture()
      assert {:error, %Ecto.Changeset{}} = Vault.update_file_version(file_version, @invalid_attrs)
      assert file_version == Vault.get_file_version!(file_version.id)
    end

    test "delete_file_version/1 deletes the file_version" do
      file_version = file_version_fixture()
      assert {:ok, %FileVersion{}} = Vault.delete_file_version(file_version)
      assert_raise Ecto.NoResultsError, fn -> Vault.get_file_version!(file_version.id) end
    end

    test "change_file_version/1 returns a file_version changeset" do
      file_version = file_version_fixture()
      assert %Ecto.Changeset{} = Vault.change_file_version(file_version)
    end
  end

  describe "uploads, integrity, versioning, and moderation" do
    import Red.AccountsFixtures

    test "stores uploaded file, computes SHA-256, verifies integrity, and creates v2" do
      user = user_fixture()
      tmp = Path.join(System.tmp_dir!(), "vault_test_#{Ecto.ULID.generate()}.md")
      File.write!(tmp, "# Project Red Spec v1")

      assert {:ok, file} =
               Vault.store_uploaded_file(user.id, %{
                 filename: "spec.md",
                 tmp_path: tmp,
                 mime_type: "text/markdown",
                 size: byte_size("# Project Red Spec v1"),
                 visibility: "public",
                 project_id: nil
               })

      assert file.filename == "spec.md"
      assert is_binary(file.sha256)
      assert {:ok, _} = Vault.verify_file_integrity(file.id)

      tmp2 = Path.join(System.tmp_dir!(), "vault_test_v2_#{Ecto.ULID.generate()}.md")
      File.write!(tmp2, "# Project Red Spec v2")

      assert {:ok, {updated, v2}} =
               Vault.upload_new_version(file.id, user.id, %{
                 filename: "spec.md",
                 tmp_path: tmp2,
                 size: byte_size("# Project Red Spec v2")
               })

      assert v2.version_number == 2
      assert updated.sha256 != file.sha256
      assert length(Vault.list_file_versions_for(file.id)) == 2

      assert {:ok, report} = Vault.report_file(file.id, user.id, "Corrupted export")
      assert report.target_type == "file"

      File.rm(tmp)
      File.rm(tmp2)
    end
  end
end
