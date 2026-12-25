defmodule Red.Frontman.CodeEditorTest do
  use Red.DataCase, async: true
  alias Red.Frontman.CodeEditor

  describe "validate_template/1" do
    test "accepts valid code templates" do
      code = "<div class=\"flex\"><h1>Hello Red</h1></div>"
      assert {:ok, ^code} = CodeEditor.validate_template(code)
    end

    test "rejects raw script tags" do
      code = "<script>alert('xss')</script>"
      assert {:error, reason} = CodeEditor.validate_template(code)
      assert reason =~ "script"
    end
  end

  describe "sanitize_css/1" do
    test "removes unsafe javascript expressions from CSS" do
      css = "body { background: expression(alert(1)); color: red; }"
      cleaned = CodeEditor.sanitize_css(css)
      refute String.contains?(cleaned, "expression")
      assert String.contains?(cleaned, "color: red;")
    end
  end

  describe "tokens_to_css/1" do
    test "converts theme map to CSS custom properties" do
      tokens = %{"primary" => "#ff0000", "font" => "Inter"}
      css = CodeEditor.tokens_to_css(tokens)
      assert String.contains?(css, "--red-primary: #ff0000;")
      assert String.contains?(css, "--red-font: Inter;")
    end
  end
end
