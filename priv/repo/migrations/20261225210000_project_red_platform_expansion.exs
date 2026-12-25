defmodule Red.Repo.Migrations.ProjectRedPlatformExpansion do
  use Ecto.Migration

  def change do
    # 1. Align frontman_layouts with Red.Frontman.Layout schema
    alter table(:frontman_layouts) do
      add_if_not_exists :custom_css, :text
      add_if_not_exists :code_template, :text
    end

    # 2. Expand users for profiles, onboarding, privacy, verification, and RBAC roles
    alter table(:users) do
      add_if_not_exists :display_name, :string
      add_if_not_exists :location, :string
      add_if_not_exists :social_links, :map, default: %{}, null: false
      add_if_not_exists :skills, {:array, :string}, default: [], null: false
      add_if_not_exists :interests, {:array, :string}, default: [], null: false
      add_if_not_exists :role, :string, default: "member", null: false
      add_if_not_exists :email_verified_at, :utc_datetime
      add_if_not_exists :onboarding_completed_at, :utc_datetime
      add_if_not_exists :is_private, :boolean, default: false, null: false
    end

    create_if_not_exists index(:users, [:role])
    create_if_not_exists index(:users, [:is_private])

    # 3. Expand posts for mainstream social media + build logs + optional IPFS refs
    alter table(:posts) do
      add_if_not_exists :post_type, :string, default: "text", null: false
      add_if_not_exists :visibility, :string, default: "public", null: false
      add_if_not_exists :media_urls, {:array, :string}, default: [], null: false
      add_if_not_exists :alt_texts, {:array, :string}, default: [], null: false
      add_if_not_exists :hashtags, {:array, :string}, default: [], null: false
      add_if_not_exists :content_warning, :string
      add_if_not_exists :link_url, :string

      add_if_not_exists :project_id,
                        references(:projects, on_delete: :nilify_all, type: :binary_id)

      add_if_not_exists :repost_of_id,
                        references(:posts, on_delete: :nilify_all, type: :binary_id)

      add_if_not_exists :quote_of_id, references(:posts, on_delete: :nilify_all, type: :binary_id)
      add_if_not_exists :status, :string, default: "published", null: false
      add_if_not_exists :scheduled_for, :utc_datetime
      add_if_not_exists :likes_count, :integer, default: 0, null: false
      add_if_not_exists :comments_count, :integer, default: 0, null: false
      add_if_not_exists :reposts_count, :integer, default: 0, null: false
      add_if_not_exists :ipfs_cid, :string
      add_if_not_exists :ipfs_pin_status, :string, default: "not_requested", null: false
      add_if_not_exists :signature_hash, :string
    end

    create_if_not_exists index(:posts, [:post_type])
    create_if_not_exists index(:posts, [:status])
    create_if_not_exists index(:posts, [:visibility])
    create_if_not_exists index(:posts, [:project_id])
    create_if_not_exists index(:posts, [:inserted_at])
    create_if_not_exists index(:posts, [:hashtags], using: :gin)

    # 4. Social interactions & safety
    create_if_not_exists table(:post_reactions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :post_id, references(:posts, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :kind, :string, default: "like", null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:post_reactions, [:post_id, :user_id, :kind])

    create_if_not_exists table(:post_comments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :post_id, references(:posts, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :parent_id, references(:post_comments, on_delete: :delete_all, type: :binary_id)
      add :body, :text, null: false
      add :deleted_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:post_comments, [:post_id])
    create_if_not_exists index(:post_comments, [:parent_id])

    create_if_not_exists table(:post_bookmarks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :post_id, references(:posts, on_delete: :delete_all, type: :binary_id), null: false
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:post_bookmarks, [:post_id, :user_id])

    create_if_not_exists table(:user_blocks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :blocker_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :blocked_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:user_blocks, [:blocker_id, :blocked_id])

    create_if_not_exists table(:user_mutes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :muter_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :muted_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:user_mutes, [:muter_id, :muted_id])

    create_if_not_exists table(:content_reports, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :reporter_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :target_type, :string, null: false
      add :target_id, :string, null: false
      add :reason, :string, null: false
      add :details, :text
      add :status, :string, default: "open", null: false
      add :reviewed_by_id, references(:users, on_delete: :nilify_all, type: :binary_id)
      add :resolution_notes, :text

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:content_reports, [:status])
    create_if_not_exists index(:content_reports, [:target_type, :target_id])

    # 5. Decentralized identity wallets, challenges & verifiable achievements
    create_if_not_exists table(:user_wallets, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :address, :string, null: false
      add :chain_id, :integer, default: 1, null: false
      add :label, :string
      add :is_primary, :boolean, default: false, null: false
      add :verified_at, :utc_datetime
      add :last_signed_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists unique_index(:user_wallets, [:address])
    create_if_not_exists index(:user_wallets, [:user_id])

    create_if_not_exists table(:wallet_challenges, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id)
      add :address, :string, null: false
      add :nonce, :string, null: false
      add :message, :text, null: false
      add :expires_at, :utc_datetime, null: false
      add :consumed_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:wallet_challenges, [:nonce])
    create_if_not_exists index(:wallet_challenges, [:address])

    create_if_not_exists table(:skill_endorsements, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :endorser_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :skill, :string, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:skill_endorsements, [:user_id, :endorser_id, :skill])

    create_if_not_exists table(:reputation_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :factor, :string, null: false
      add :delta, :integer, null: false
      add :reason, :string, null: false
      add :source_type, :string
      add :source_id, :string

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists index(:reputation_events, [:user_id])

    create_if_not_exists table(:user_achievements, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :slug, :string, null: false
      add :title, :string, null: false
      add :description, :text
      add :icon, :string, default: "hero-trophy"
      add :attestation_cid, :string
      add :awarded_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:user_achievements, [:user_id, :slug])

    # 6. Expand projects for developer collaboration
    alter table(:projects) do
      add_if_not_exists :category, :string, default: "software", null: false
      add_if_not_exists :tech_stack, {:array, :string}, default: [], null: false
      add_if_not_exists :repo_url, :string
      add_if_not_exists :website_url, :string
      add_if_not_exists :visibility, :string, default: "public", null: false
      add_if_not_exists :license, :string
      add_if_not_exists :cover_url, :string
      add_if_not_exists :status, :string, default: "building", null: false
      add_if_not_exists :looking_for_developers, :boolean, default: false, null: false
      add_if_not_exists :required_skills, {:array, :string}, default: [], null: false
      add_if_not_exists :open_roles, {:array, :string}, default: [], null: false
    end

    create_if_not_exists index(:projects, [:status])
    create_if_not_exists index(:projects, [:category])
    create_if_not_exists index(:projects, [:looking_for_developers])

    create_if_not_exists table(:project_milestones, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :title, :string, null: false
      add :description, :text
      add :status, :string, default: "open", null: false
      add :due_date, :date

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:project_milestones, [:project_id])

    create_if_not_exists table(:project_tasks, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :milestone_id, references(:project_milestones, on_delete: :nilify_all, type: :binary_id)
      add :assignee_id, references(:users, on_delete: :nilify_all, type: :binary_id)
      add :title, :string, null: false
      add :description, :text
      add :status, :string, default: "todo", null: false
      add :priority, :string, default: "normal", null: false

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists index(:project_tasks, [:project_id])

    create_if_not_exists table(:collaboration_requests, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :applicant_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false
      add :requested_role, :string, default: "contributor", null: false
      add :message, :text
      add :status, :string, default: "pending", null: false
      add :reviewed_by_id, references(:users, on_delete: :nilify_all, type: :binary_id)

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists unique_index(:collaboration_requests, [:project_id, :applicant_id])

    create_if_not_exists table(:project_followers, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, on_delete: :delete_all, type: :binary_id),
        null: false

      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:project_followers, [:project_id, :user_id])

    # 7. Events expansion & registrations
    alter table(:hackathons) do
      add_if_not_exists :event_type, :string, default: "hackathon", null: false
      add_if_not_exists :description, :text
      add_if_not_exists :location, :string
      add_if_not_exists :is_online, :boolean, default: true, null: false
      add_if_not_exists :registration_url, :string

      add_if_not_exists :organizer_id,
                        references(:users, on_delete: :nilify_all, type: :binary_id)
    end

    create_if_not_exists table(:event_registrations, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :hackathon_id, references(:hackathons, on_delete: :delete_all, type: :binary_id),
        null: false

      add :user_id, references(:users, on_delete: :delete_all, type: :binary_id), null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists unique_index(:event_registrations, [:hackathon_id, :user_id])

    # 8. Messages & Files enhancements
    alter table(:messages) do
      add_if_not_exists :is_pinned, :boolean, default: false, null: false
      add_if_not_exists :attachments, :map, default: %{}, null: false
      add_if_not_exists :link_preview, :map
    end

    alter table(:files) do
      add_if_not_exists :visibility, :string, default: "private", null: false
      add_if_not_exists :ipfs_pin_status, :string, default: "not_requested", null: false
      add_if_not_exists :sha256, :string
      add_if_not_exists :pin_error, :text
    end

    # 9. Persistent Zade / Sentinel Audit Events
    create_if_not_exists table(:audit_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :actor, :string, null: false
      add :action, :string, null: false
      add :target, :string, null: false
      add :payload, :map, default: %{}, null: false
      add :outcome, :string, default: "success", null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists index(:audit_events, [:action])
    create_if_not_exists index(:audit_events, [:inserted_at])
  end
end
