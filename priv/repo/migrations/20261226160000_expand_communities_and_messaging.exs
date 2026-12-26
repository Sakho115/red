defmodule Red.Repo.Migrations.ExpandCommunitiesAndMessaging do
  use Ecto.Migration

  def change do
    alter table(:servers) do
      add_if_not_exists :category, :string, default: "engineering", null: false
      add_if_not_exists :rules, :text
      add_if_not_exists :avatar_url, :string
      add_if_not_exists :banner_url, :string
    end

    alter table(:channels) do
      add_if_not_exists :dm_kind, :string
      add_if_not_exists :request_status, :string, default: "accepted", null: false

      add_if_not_exists :initiator_id,
                        references(:users, on_delete: :nilify_all, type: :binary_id)
    end

    alter table(:channel_members) do
      add_if_not_exists :last_read_at, :utc_datetime
    end

    create_if_not_exists table(:community_membership_requests, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :server_id, references(:servers, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :message, :text
      add :status, :string, default: "pending", null: false
      add :reviewed_by_id, references(:users, on_delete: :nilify_all, type: :binary_id)

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists unique_index(:community_membership_requests, [:server_id, :user_id])
    create_if_not_exists index(:community_membership_requests, [:server_id, :status])
    create_if_not_exists index(:messages, [:channel_id, :inserted_at])
    create_if_not_exists index(:messages, [:channel_id, :is_pinned])
  end
end
