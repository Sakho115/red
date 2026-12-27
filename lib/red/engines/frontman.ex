defmodule Red.Frontman do
  @moduledoc """
  Red.Frontman Context: Entrypoint for dynamic layout generation, SDUI evaluation,
  and Web3 frontend management.
  """
  import Ecto.Query, warn: false
  alias Red.Repo
  alias Red.Frontman.{Layout, Widget, Compiler, Cache}

  def list_layouts do
    Repo.all(from l in Layout, where: l.is_active == true, preload: [:widgets])
  end

  def get_layout_by_slug(slug) when is_binary(slug) do
    Repo.one(
      from l in Layout, where: l.slug == ^slug and l.is_active == true, preload: [:widgets]
    )
  end

  def create_layout(attrs \\ %{}) do
    %Layout{}
    |> Layout.changeset(attrs)
    |> Repo.insert()
  end

  def create_widget(layout, attrs) when is_map(attrs) do
    normalized_attrs =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.put("layout_id", layout.id)

    %Widget{}
    |> Widget.changeset(normalized_attrs)
    |> Repo.insert()
  end

  def update_layout(%Layout{} = layout, attrs) do
    case layout
         |> Layout.changeset(attrs)
         |> Repo.update() do
      {:ok, updated_layout} ->
        invalidate_layout_cache(updated_layout.slug)
        {:ok, updated_layout}

      error ->
        error
    end
  end

  def update_layout_code(%Layout{} = layout, code_template) do
    alias Red.Frontman.CodeEditor

    with {:ok, valid_code} <- CodeEditor.validate_template(code_template) do
      update_layout(layout, %{code_template: valid_code})
    end
  end

  def update_layout_css(%Layout{} = layout, custom_css) do
    alias Red.Frontman.CodeEditor

    clean_css = CodeEditor.sanitize_css(custom_css)
    update_layout(layout, %{custom_css: clean_css})
  end

  def generate_layout(slug \\ "default") do
    case Cache.get(slug) do
      {:ok, compiled} ->
        compiled

      _ ->
        layout = get_layout_by_slug(slug)

        compiled =
          if layout do
            Compiler.compile_layout(layout)
          else
            Compiler.compile_layout(Compiler.default_web3_layout())
          end

        Cache.put(slug, compiled)
        compiled
    end
  end

  def invalidate_layout_cache(slug) do
    Cache.invalidate(slug)
  end

  def registered_widgets do
    Red.Frontman.Registry.list_registered_widgets()
  end
end
