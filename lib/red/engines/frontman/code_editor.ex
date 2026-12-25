defmodule Red.Frontman.CodeEditor do
  @moduledoc """
  Strict validation and token generation engine for Frontman SDUI layouts.

  Project Red prohibits arbitrary user-supplied Elixir, JavaScript, raw HTML
  scripts, inline event handlers, CSS `@import`, or `url(...)` directives.
  Customization is limited to validated component schemas and allowlisted
  `--red-*` design tokens.
  """

  @allowed_token_keys ~w(
    primary
    primary-hover
    surface
    surface-alt
    border
    text
    text-muted
    font
    radius
    accent
  )

  @forbidden_template_patterns [
    ~r/<\s*script\b/i,
    ~r/<\s*iframe\b/i,
    ~r/<\s*object\b/i,
    ~r/<\s*embed\b/i,
    ~r/<\s*svg\b[^>]*\bon\w+\s*=/i,
    ~r/\bon[a-z]+\s*=/i,
    ~r/javascript\s*:/i,
    ~r/vbscript\s*:/i,
    ~r/data\s*:\s*text\/html/i,
    ~r/<%.*%>/s
  ]

  @forbidden_css_patterns [
    ~r/expression\s*\(/i,
    ~r/javascript\s*:/i,
    ~r/@import\b/i,
    ~r/url\s*\(/i,
    ~r/<\s*\/?\s*style\b/i,
    ~r/behavior\s*:/i,
    ~r/-moz-binding\s*:/i
  ]

  @doc """
  Validates a declarative layout template snippet.
  Rejects executable scripts, inline event handlers, Elixir ERB/HEEx evaluation
  tags, iframes, and oversized payloads.
  """
  def validate_template(nil), do: {:ok, nil}

  def validate_template(code) when is_binary(code) do
    cond do
      String.length(code) > 50_000 ->
        {:error, "Template exceeds maximum allowed size of 50KB."}

      Enum.any?(@forbidden_template_patterns, &Regex.match?(&1, code)) ->
        {:error,
         "Unsafe markup or script execution is prohibited in Frontman templates. Use validated schema widgets instead."}

      true ->
        {:ok, String.trim(code)}
    end
  end

  @doc """
  Sanitizes custom CSS blocks by stripping unsafe directives and limiting size.
  """
  def sanitize_css(nil), do: ""

  def sanitize_css(css) when is_binary(css) do
    css
    |> String.slice(0, 10_000)
    |> strip_patterns(@forbidden_css_patterns)
    |> String.trim()
  end

  @doc """
  Converts an allowlisted design token map into safe `--red-*` CSS custom properties.
  Unrecognized keys and unsafe values are silently dropped.
  """
  def tokens_to_css(tokens) when is_map(tokens) do
    tokens
    |> Enum.filter(fn {k, v} ->
      key = to_string(k)
      key in @allowed_token_keys and is_binary(v) and safe_css_value?(v)
    end)
    |> Enum.map_join("\n", fn {k, v} -> "--red-#{k}: #{String.trim(v)};" end)
  end

  def tokens_to_css(_), do: ""

  def allowed_token_keys, do: @allowed_token_keys

  defp strip_patterns(input, patterns) do
    Enum.reduce(patterns, input, fn pattern, acc ->
      Regex.replace(pattern, acc, "")
    end)
  end

  defp safe_css_value?(value) do
    Regex.match?(~r/^[#a-zA-Z0-9(),.%\s\-]+$/, value) and String.length(value) <= 64
  end
end
