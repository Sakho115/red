defmodule Red.Integrations.Git do
  @moduledoc """
  Fetches public repository commit activity from GitHub via `Req`.

  Does **not** fall back to fabricated mock commits when an API call fails;
  errors are returned explicitly so the UI can show an honest degraded state.
  """
  require Logger

  @doc """
  Fetches recent commits from a GitHub repository URL.
  """
  def fetch_recent_commits(repo_url, branch \\ "main")

  def fetch_recent_commits(nil, _branch), do: {:error, :missing_repo_url}
  def fetch_recent_commits("", _branch), do: {:error, :missing_repo_url}

  def fetch_recent_commits(repo_url, branch) when is_binary(repo_url) do
    case parse_repo_path(repo_url) do
      {:ok, repo_path} ->
        api_url = "https://api.github.com/repos/#{repo_path}/commits"

        case Req.get(api_url,
               params: [sha: branch, per_page: 5],
               headers: [{"accept", "application/vnd.github.v3+json"}],
               retry: :safe_transient
             ) do
          {:ok, %Req.Response{status: 200, body: body}} when is_list(body) ->
            commits =
              Enum.map(Enum.take(body, 5), fn commit ->
                %{
                  sha: commit["sha"],
                  message: get_in(commit, ["commit", "message"]) || "",
                  author: get_in(commit, ["commit", "author", "name"]) || "Unknown",
                  url: commit["html_url"],
                  date: get_in(commit, ["commit", "author", "date"])
                }
              end)

            {:ok, commits}

          {:ok, %Req.Response{status: status}} ->
            Logger.warning("GitHub API returned status #{status} for #{repo_path}")
            {:error, {:http_error, status}}

          {:error, reason} ->
            Logger.warning("GitHub API request failed for #{repo_path}: #{inspect(reason)}")
            {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_repo_path(url) do
    cleaned = url |> String.trim() |> String.trim_trailing("/") |> String.trim_trailing(".git")

    case URI.parse(cleaned) do
      %URI{host: host, path: path}
      when host in ["github.com", "www.github.com"] and is_binary(path) ->
        case path |> String.trim_leading("/") |> String.split("/") do
          [owner, repo | _] ->
            if Regex.match?(~r/^[a-zA-Z0-9._-]+$/, owner) and
                 Regex.match?(~r/^[a-zA-Z0-9._-]+$/, repo) do
              {:ok, "#{owner}/#{repo}"}
            else
              {:error, :invalid_repo_url}
            end

          _ ->
            {:error, :invalid_repo_url}
        end

      _ ->
        {:error, :unsupported_host}
    end
  end
end
