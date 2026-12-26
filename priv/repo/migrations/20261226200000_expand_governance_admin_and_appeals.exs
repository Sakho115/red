defmodule Red.Repo.Migrations.ExpandGovernanceAdminAndAppeals do
  use Ecto.Migration

  def change do
    create_if_not_exists table(:community_proposals, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :server_id, references(:servers, on_delete: :delete_all, type: :binary_id)
      add :author_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :title, :string, null: false
      add :description, :text, null: false
      add :category, :string, default: "general", null: false
      add :options, {:array, :string}, default: ["Approve", "Reject", "Abstain"], null: false
      add :status, :string, default: "open", null: false
      add :closes_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:community_proposals, [:server_id, :status])
    create_if_not_exists index(:community_proposals, [:inserted_at])

    create_if_not_exists table(:community_votes, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :proposal_id,
          references(:community_proposals, on_delete: :delete_all, type: :binary_id),
          null: false

      add :voter_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :option_index, :integer, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:community_votes, [:proposal_id, :voter_id])
    create_if_not_exists index(:community_votes, [:proposal_id])

    create_if_not_exists table(:moderation_appeals, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :report_id, references(:content_reports, on_delete: :nilify_all, type: :binary_id)
      add :subject, :string, null: false
      add :message, :text, null: false
      add :status, :string, default: "open", null: false
      add :reviewer_notes, :text
      add :reviewed_by_id, references(:users, on_delete: :nilify_all, type: :binary_id)

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:moderation_appeals, [:status, :inserted_at])
    create_if_not_exists index(:moderation_appeals, [:user_id])

    create_if_not_exists table(:system_announcements, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :author_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :title, :string, null: false
      add :body, :text, null: false
      add :severity, :string, default: "info", null: false
      add :is_active, :boolean, default: true, null: false
      add :expires_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:system_announcements, [:is_active, :inserted_at])

    # Performance audit indexes
    create_if_not_exists index(:files, [:uploader_id])
    create_if_not_exists index(:files, [:project_id])
    create_if_not_exists index(:file_versions, [:file_id, :version_number])
    create_if_not_exists index(:wallets, [:user_id])
    create_if_not_exists index(:user_tokens, [:user_id, :type])
    create_if_not_exists index(:activities, [:project_id, :inserted_at])
    create_if_not_exists index(:content_reports, [:status, :inserted_at])
  end
end
