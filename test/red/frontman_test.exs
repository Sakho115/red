defmodule Red.FrontmanTest do
  use Red.DataCase


  alias Red.Frontman
  alias Red.Frontman.{Compiler, Cache}

  describe "Red frontman domain engine" do
    test "registered_widgets returns component registry metadata" do
      widgets = Frontman.registered_widgets()
      assert is_map(widgets)
      assert Map.has_key?(widgets, "feed")
      assert Map.has_key?(widgets, "token_gate")
      assert Map.has_key?(widgets, "identity_card")
    end

    test "Compiler.default_web3_layout provides fallback SDUI schema" do
      default_layout = Compiler.default_web3_layout()
      assert is_map(default_layout)
      assert is_list(default_layout.widgets)
      assert length(default_layout.widgets) == 6
    end

    test "Compiler.compile_layout generates executable layout structure" do
      compiled = Compiler.compile_layout(Compiler.default_web3_layout())
      assert compiled.type == "four_pane"
      assert is_list(compiled.widgets)
      first_widget = List.first(compiled.widgets)
      assert first_widget.widget_type == "identity_card"
    end

    test "Cache stores and invalidates compiled layout trees" do
      slug = "test-slug-#{System.unique_integer()}"
      compiled_data = %{title: "Test Layout", widgets: []}

      assert Cache.get(slug) == {:error, :not_found}
      :ok = Cache.put(slug, compiled_data)
      assert Cache.get(slug) == {:ok, compiled_data}
      :ok = Cache.invalidate(slug)
      assert Cache.get(slug) == {:error, :not_found}
    end

    test "generate_layout/1 returns compiled layout from database or fallback" do
      compiled = Frontman.generate_layout("non-existent-slug-#{System.unique_integer()}")
      assert is_map(compiled)
      assert compiled.type == "four_pane"
    end
  end
end
