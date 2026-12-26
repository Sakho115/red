defmodule Red.Repo.Migrations.ExpandPostsPollsAndNotifications do
  use Ecto.Migration

  def change do
    alter table(:posts) do
      add_if_not_exists :code_language, :string
      add_if_not_exists :is_pinned, :boolean, default: false, null: false
      add_if_not_exists :poll_options, {:array, :string}, default: [], null: false
      add_if_not_exists :poll_expires_at, :utc_datetime
    end

    create_if_not_exists table(:poll_votes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :post_id, references(:posts, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :option_index, :integer, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:poll_votes, [:post_id, :user_id])
    create_if_not_exists index(:poll_votes, [:post_id])

    create_if_not_exists table(:hidden_posts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :post_id, references(:posts, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:hidden_posts, [:post_id, :user_id])
    create_if_not_exists index(:post_comments, [:user_id])

    alter table(:notifications) do
      add_if_not_exists :dedup_key, :string
      add_if_not_exists :link, :string
    end

    create_if_not_exists index(:notifications, [:user_id, :dedup_key, :inserted_at])
    create_if_not_exists index(:notifications, [:user_id, :read_at])
  end
end
