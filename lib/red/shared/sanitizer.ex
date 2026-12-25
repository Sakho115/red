defmodule Red.Shared.Sanitizer do
  @moduledoc """
  Sanitization utilities for text inputs, HTML tags, and code snippets across Red.
  """

  @doc """
  Trims leading/trailing whitespaces and replaces HTML tags.
  """
  def sanitize_text(nil), do: ""

  def sanitize_text(text) when is_binary(text) do
    text
    |> String.trim()
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
