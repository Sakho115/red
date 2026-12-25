defmodule EngHub.Repo.Migrations.CreateFrontmanLayouts do
  use Ecto.Migration

  def change do
    create table(:frontman_layouts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :tree_schema, :map, default: %{}, null: false
      add :web3_rules, :map, default: %{}, null: false
      add :is_active, :boolean, default: true, null: false
      add :user_id, references(:users, on_delete: :nilify_all, type: :binary_id)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:frontman_layouts, [:slug])
    create index(:frontman_layouts, [:user_id])

    create table(:frontman_widgets, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :layout_id, references(:frontman_layouts, on_delete: :delete_all, type: :binary_id)
      add :widget_type, :string, null: false
      add :position, :integer, default: 0, null: false
      add :config, :map, default: %{}, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:frontman_widgets, [:layout_id])
    create index(:frontman_widgets, [:widget_type])
  end
end
