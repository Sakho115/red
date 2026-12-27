defmodule Red.Engines.Frontman.IntegrationTest do
  use Red.DataCase, async: false

  alias Red.Frontman
  alias Red.Frontman.{Cache, Layout, Widget}

  describe "Frontman PostgreSQL and Cache pipeline" do
    test "creates layout and widgets with atom or string keys and compiles via generate_layout/1" do
      slug = "engine-layout-#{System.unique_integer([:positive])}"

      on_exit(fn -> Cache.invalidate(slug) end)

      assert {:ok, layout} =
               Frontman.create_layout(%{
                 name: "Engine Test Hub",
                 slug: slug,
                 tree_schema: %{
                   "type" => "three_pane",
                   "title" => "Engine Hub",
                   "grid_cols" => 12
                 }
               })

      assert {:ok, _w1} =
               Frontman.create_widget(layout, %{widget_type: "feed", position: 2})

      assert {:ok, _w2} =
               Frontman.create_widget(layout, %{"widget_type" => "chat_pane", "position" => 1})

      compiled = Frontman.generate_layout(slug)
      assert compiled.type == "three_pane"
      assert compiled.title == "Engine Hub"
      assert [%{widget_type: "chat_pane"}, %{widget_type: "feed"}] = compiled.widgets
      assert {:ok, ^compiled} = Cache.get(slug)

      # Updating layout invalidates compiled cache entry
      assert {:ok, _updated} = Frontman.update_layout(layout, %{name: "Renamed Hub"})
      assert Cache.get(slug) == {:error, :not_found}
    end

    test "update_layout_code/2 and update_layout_css/2 enforce CodeEditor policies and clear cache" do
      slug = "code-css-#{System.unique_integer([:positive])}"
      on_exit(fn -> Cache.invalidate(slug) end)

      {:ok, layout} = Frontman.create_layout(%{name: "Custom", slug: slug})
      _ = Frontman.generate_layout(slug)

      assert {:error, _reason} =
               Frontman.update_layout_code(layout, "<script>stealCookies()</script>")

      assert {:ok, updated} =
               Frontman.update_layout_code(layout, "  <section>Valid Shell</section>  ")

      assert updated.code_template == "<section>Valid Shell</section>"

      assert {:ok, css_updated} =
               Frontman.update_layout_css(updated, ".panel { color: #222; @import 'bad.css'; }")

      assert css_updated.custom_css =~ "color: #222;"
      refute css_updated.custom_css =~ "@import"
      assert Cache.get(slug) == {:error, :not_found}
    end

    test "enforces Layout and Widget changeset constraints" do
      bad_slug = Layout.changeset(%Layout{}, %{name: "Bad", slug: "INVALID SLUG!"})
      refute bad_slug.valid?

      bad_widget =
        Widget.changeset(%Widget{}, %{
          layout_id: Ecto.ULID.generate(),
          widget_type: "arbitrary_html",
          position: -1
        })

      refute bad_widget.valid?
      assert bad_widget.errors[:widget_type]
      assert bad_widget.errors[:position]
    end
  end
end
