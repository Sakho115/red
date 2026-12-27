defmodule Red.Engines.Frontman.UnitTest do
  use ExUnit.Case, async: true

  alias Red.Frontman.{Cache, CodeEditor, Compiler, Registry, Widget}

  describe "Registry" do
    test "contains all 6 canonical widgets and returns nil for unknown types" do
      widgets = Registry.list_registered_widgets()
      assert map_size(widgets) == 6

      for type <- Widget.valid_widget_types() do
        entry = Registry.lookup(type)
        assert is_map(entry)
        assert is_binary(entry.name)
      end

      assert is_nil(Registry.lookup("nonexistent_widget"))
    end
  end

  describe "Compiler" do
    test "compiles ordered widgets including map widgets omitting explicit position" do
      layout = %{
        tree_schema: %{"type" => "split", "title" => "Workspace", "grid_cols" => 8},
        widgets: [
          %{widget_type: "feed", position: 5, config: %{"limit" => 10}},
          %{widget_type: "identity_card", config: %{}},
          %Widget{widget_type: "chat_pane", position: 2, config: %{"channel" => "dev"}}
        ]
      }

      compiled = Compiler.compile_layout(layout)
      assert compiled.type == "split"
      assert compiled.title == "Workspace"
      assert compiled.grid_cols == 8
      assert %DateTime{} = compiled.compiled_at

      assert [
               %{widget_type: "identity_card", position: 0},
               %{widget_type: "chat_pane", position: 2},
               %{widget_type: "feed", position: 5}
             ] = compiled.widgets
    end

    test "compiles default web3 layout cleanly" do
      compiled = Compiler.compile_layout(Compiler.default_web3_layout())
      assert length(compiled.widgets) == 6
    end
  end

  describe "CodeEditor security validation" do
    test "rejects scripts, event handlers, javascript URIs, iframes, HEEx tags, and >50KB templates" do
      bad_inputs = [
        "<script>alert(1)</script>",
        "<iframe src=\"https://evil.test\"></iframe>",
        "<img src=x onerror=\"alert(1)\">",
        "<a href=\"javascript:void(0)\">click</a>",
        "<%= System.cmd(\"id\", []) %>",
        String.duplicate("a", 50_001)
      ]

      for input <- bad_inputs do
        assert {:error, _msg} = CodeEditor.validate_template(input)
      end

      assert {:ok, nil} = CodeEditor.validate_template(nil)
      assert {:ok, "<div>Safe</div>"} = CodeEditor.validate_template("  <div>Safe</div>  ")
    end

    test "sanitizes CSS directives and generates safe allowlisted tokens" do
      assert CodeEditor.sanitize_css(nil) == ""

      cleaned =
        CodeEditor.sanitize_css(
          "@import url('evil.css'); .box { background: url(javascript:1); color: #111; }"
        )

      refute cleaned =~ "@import"
      refute cleaned =~ "url("
      refute cleaned =~ "javascript:"
      assert cleaned =~ "color: #111;"

      tokens = %{
        "primary" => "#dc2626",
        "radius" => "0.5rem",
        "evil-key" => "10px",
        "font" => "url(bad);"
      }

      css_vars = CodeEditor.tokens_to_css(tokens)
      assert css_vars =~ "--red-primary: #dc2626;"
      assert css_vars =~ "--red-radius: 0.5rem;"
      refute css_vars =~ "evil-key"
      refute css_vars =~ "url("
    end
  end

  describe "Cache" do
    test "stores, returns, and invalidates compiled trees" do
      slug = "frontman-unit-#{System.unique_integer([:positive])}"
      tree = %{type: "four_pane", widgets: []}

      assert Cache.get(slug) == {:error, :not_found}
      assert :ok = Cache.put(slug, tree)
      assert {:ok, ^tree} = Cache.get(slug)
      assert :ok = Cache.invalidate(slug)
      assert Cache.get(slug) == {:error, :not_found}
    end
  end
end
