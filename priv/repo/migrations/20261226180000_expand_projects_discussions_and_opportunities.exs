defmodule Red.Repo.Migrations.ExpandProjectsDiscussionsAndOpportunities do
  use Ecto.Migration

  def change do
    alter table(:projects) do
      add_if_not_exists :primary_language, :string
      add_if_not_exists :demo_url, :string
      add_if_not_exists :docs_url, :string
      add_if_not_exists :is_open_source, :boolean, default: true, null: false
      add_if_not_exists :is_featured, :boolean, default: false, null: false
      add_if_not_exists :screenshots, {:array, :string}, default: [], null: false
    end

    create_if_not_exists index(:projects, [:visibility, :status])
    create_if_not_exists index(:projects, [:primary_language])
    create_if_not_exists index(:projects, [:looking_for_developers])

    create_if_not_exists table(:project_bookmarks, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:project_bookmarks, [:project_id, :user_id])
    create_if_not_exists index(:project_bookmarks, [:user_id])

    create_if_not_exists table(:project_invitations, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :inviter_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :invitee_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :role, :string, default: "editor", null: false
      add :status, :string, default: "pending", null: false

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists unique_index(:project_invitations, [:project_id, :invitee_id])
    create_if_not_exists index(:project_invitations, [:invitee_id, :status])

    create_if_not_exists table(:project_announcements, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :author_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :title, :string, null: false
      add :body, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:project_announcements, [:project_id, :inserted_at])

    alter table(:threads) do
      add_if_not_exists :tags, {:array, :string}, default: [], null: false
      add_if_not_exists :code_snippet, :text
      add_if_not_exists :code_language, :string
      add_if_not_exists :upvotes_count, :integer, default: 0, null: false
      add_if_not_exists :accepted_comment_id, :binary_id
    end

    create_if_not_exists index(:threads, [:type, :category])
    create_if_not_exists index(:threads, [:inserted_at])

    create_if_not_exists table(:thread_votes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :thread_id, references(:threads, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:thread_votes, [:thread_id, :user_id])

    create_if_not_exists table(:thread_bookmarks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :thread_id, references(:threads, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:thread_bookmarks, [:thread_id, :user_id])

    alter table(:comments) do
      add_if_not_exists :parent_id,
                        references(:comments, on_delete: :nilify_all, type: :binary_id)

      add_if_not_exists :code_snippet, :text
      add_if_not_exists :code_language, :string
      add_if_not_exists :upvotes_count, :integer, default: 0, null: false
    end

    create_if_not_exists index(:comments, [:thread_id, :parent_id])

    create_if_not_exists table(:comment_votes, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :comment_id, references(:comments, on_delete: :delete_all, type: :binary_id),
        null: false

      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:comment_votes, [:comment_id, :user_id])

    alter table(:listings) do
      add_if_not_exists :category, :string, default: "tool", null: false
      add_if_not_exists :tags, {:array, :string}, default: [], null: false
      add_if_not_exists :expires_at, :utc_datetime
      add_if_not_exists :external_url, :string
      add_if_not_exists :location, :string
      add_if_not_exists :is_open_source, :boolean, default: true, null: false
    end

    create_if_not_exists index(:listings, [:category, :status])
    create_if_not_exists index(:listings, [:expires_at])

    create_if_not_exists table(:saved_opportunities, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :listing_id, references(:listings, on_delete: :delete_all, type: :binary_id),
        null: false

      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:saved_opportunities, [:listing_id, :user_id])

    create_if_not_exists table(:opportunity_applications, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :listing_id, references(:listings, on_delete: :delete_all, type: :binary_id),
        null: false

      add :applicant_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :message, :text, null: false
      add :portfolio_url, :string
      add :status, :string, default: "pending", null: false

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists unique_index(:opportunity_applications, [:listing_id, :applicant_id])
    create_if_not_exists index(:opportunity_applications, [:applicant_id])
  end
end
