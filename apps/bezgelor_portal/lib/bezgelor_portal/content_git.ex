defmodule BezgelorPortal.ContentGit do
  @moduledoc """
  The git side of the content editor (`BezgelorPortalWeb.Admin.ContentSpawnsLive`): whether the
  file it writes has uncommitted changes, their diff, and a commit of that file alone.

  It runs `git` in the directory of the file, so it works on the checkout the server runs from
  (development: `apps/bezgelor_data/priv/custom` is that checkout's directory). A commit takes the
  author from the checkout's git configuration and touches no other file, whatever else is
  changed in the working tree. A release has no checkout: every function answers
  `{:error, :not_a_repository}` there.
  """

  @type status :: :clean | :modified | :untracked

  @doc "Whether the content editor may write files and commit (`config :bezgelor_portal, :content_editor`)."
  @spec enabled?() :: boolean()
  def enabled?, do: Application.get_env(:bezgelor_portal, :content_editor, false) == true

  @doc "The checkout's branch and last commit: `{:ok, %{branch, head}}`."
  @spec info(String.t()) :: {:ok, map()} | {:error, term()}
  def info(file) do
    with {:ok, branch} <- git(file, ["rev-parse", "--abbrev-ref", "HEAD"]),
         {:ok, head} <- git(file, ["log", "-1", "--format=%h %s"]) do
      {:ok, %{branch: String.trim(branch), head: String.trim(head)}}
    end
  end

  @doc "Whether `file` differs from the last commit."
  @spec status(String.t()) :: {:ok, status()} | {:error, term()}
  def status(file) do
    if File.exists?(file) do
      case git(file, ["status", "--porcelain", "--", Path.basename(file)]) do
        {:ok, ""} -> {:ok, :clean}
        {:ok, "??" <> _} -> {:ok, :untracked}
        {:ok, _} -> {:ok, :modified}
        error -> error
      end
    else
      with {:ok, _} <- git_dir(file), do: {:ok, :clean}
    end
  end

  @doc "The uncommitted changes of `file` as a unified diff (all of it for a new file)."
  @spec diff(String.t()) :: {:ok, String.t()} | {:error, term()}
  def diff(file) do
    case status(file) do
      {:ok, :untracked} ->
        # --no-index exits 1 when the files differ, which they do.
        case git(
               file,
               ["diff", "--no-color", "--no-index", "--", "/dev/null", Path.basename(file)],
               [0, 1]
             ) do
          {:ok, out} -> {:ok, out}
          error -> error
        end

      {:ok, _} ->
        git(file, ["diff", "--no-color", "--", Path.basename(file)])

      error ->
        error
    end
  end

  @doc """
  Commit `file` alone with `message` (`git add` then `git commit -- file`): `{:ok, "abc1234 message"}`,
  `{:error, :nothing_to_commit}` when it has no changes, `{:error, {:git, output}}` when git refuses.
  """
  @spec commit(String.t(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def commit(file, message) do
    message = String.trim(message || "")
    name = Path.basename(file)

    cond do
      message == "" ->
        {:error, :empty_message}

      status(file) == {:ok, :clean} ->
        {:error, :nothing_to_commit}

      true ->
        with {:ok, _} <- git(file, ["add", "--", name]),
             {:ok, _} <- git(file, ["commit", "--quiet", "-m", message, "--", name]),
             {:ok, head} <- git(file, ["log", "-1", "--format=%h %s"]) do
          {:ok, String.trim(head)}
        end
    end
  end

  @doc "Push the current branch to its upstream (`git push`)."
  @spec push(String.t()) :: {:ok, String.t()} | {:error, term()}
  def push(file), do: git(file, ["push", "--quiet"])

  defp git_dir(file), do: git(file, ["rev-parse", "--show-toplevel"])

  defp git(file, args, ok_codes \\ [0]) do
    dir = Path.dirname(file)

    cond do
      not File.dir?(dir) ->
        {:error, :not_a_repository}

      System.find_executable("git") == nil ->
        {:error, :git_missing}

      true ->
        case System.cmd("git", ["-C", dir | args],
               stderr_to_stdout: true,
               env: [{"GIT_TERMINAL_PROMPT", "0"}]
             ) do
          {out, code} ->
            cond do
              code in ok_codes -> {:ok, out}
              out =~ "not a git repository" -> {:error, :not_a_repository}
              true -> {:error, {:git, String.trim(out)}}
            end
        end
    end
  end
end
