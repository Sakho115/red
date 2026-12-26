defmodule Red.Repo.Migrations.ExpandAccountsAndProfiles do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add_if_not_exists :password_hash, :string
      add_if_not_exists :timezone, :string
      add_if_not_exists :show_timezone, :boolean, default: true, null: false
      add_if_not_exists :programming_languages, {:array, :string}, default: [], null: false
      add_if_not_exists :experience, {:array, :map}, default: [], null: false
      add_if_not_exists :education, {:array, :map}, default: [], null: false
      add_if_not_exists :portfolio_links, {:array, :map}, default: [], null: false
      add_if_not_exists :github_username, :string
      add_if_not_exists :github_url, :string

      add_if_not_exists :pinned_post_id,
                        references(:posts, on_delete: :nilify_all, type: :binary_id)

      add_if_not_exists :suspended_at, :utc_datetime
      add_if_not_exists :suspended_reason, :string
    end

    create_if_not_exists index(:users, [:suspended_at])
    create_if_not_exists index(:user_tokens, [:type, :inserted_at])
  end
end
