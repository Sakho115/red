defmodule Red.Oracle.ContentFilter do
  @moduledoc """
  Transparent rule-based content moderation helper for Oracle.

  When an external AI provider is not configured (`ORACLE_AI_PROVIDER=disabled`),
  this module uses explicit, inspectable rule heuristics only and never
  fabricates AI classification scores.
  """

  @phishing_domains ~w(
    phish-wallet.xyz
    claiming-airdrop.top
    free-nft-claim.click
    wallet-verify-airdrop.com
  )

  @secret_request_patterns [
    ~r/\b(seed\s*phrase|recovery\s*phrase|private\s*key|12\s*words|24\s*words)\b/i
  ]

  @doc """
  Evaluates text content using rule-based safety checks.
  Returns `{:ok, :clean}` or `{:flagged, reason, %{engine: :rules, detail: ...}}`.
  """
  def evaluate_content(text) when is_binary(text) do
    downcased = String.downcase(text)
    alpha = String.replace(text, ~r/[^a-zA-Z]/, "")
    upper = String.replace(text, ~r/[^A-Z]/, "")

    cond do
      Enum.any?(@phishing_domains, &String.contains?(downcased, &1)) ->
        {:flagged, :phishing_detected}

      Enum.any?(@secret_request_patterns, &Regex.match?(&1, text)) ->
        {:flagged, :credential_solicitation}

      String.length(alpha) > 16 and String.length(upper) > String.length(alpha) * 0.85 ->
        {:flagged, :caps_spam}

      true ->
        {:ok, :clean}
    end
  end

  def evaluate_content(_), do: {:ok, :clean}

  @doc """
  Reports whether an external AI moderation provider is configured.
  """
  def ai_provider_status do
    cfg = Application.get_env(:red, :oracle_ai, [])
    provider = Keyword.get(cfg, :provider, "disabled")
    api_key = Keyword.get(cfg, :api_key)

    if provider != "disabled" and is_binary(api_key) and api_key != "" do
      %{configured?: true, provider: provider}
    else
      %{configured?: false, provider: :rule_based_only}
    end
  end
end
