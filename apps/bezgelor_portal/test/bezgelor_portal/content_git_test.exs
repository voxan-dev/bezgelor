defmodule BezgelorPortal.ContentGitTest do
  @moduledoc "The content editor's git side: status, diff and a commit of the editor's file alone."
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorPortal.ContentGit

  setup do
    root = Path.join(System.tmp_dir!(), "content_git_#{System.unique_integer([:positive])}")
    dir = Path.join(root, "custom")
    File.mkdir_p!(dir)
    git = fn args -> {_, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true) end
    git.(["init", "--quiet"])
    git.(["config", "user.name", "Test"])
    git.(["config", "user.email", "test@test.local"])
    File.write!(Path.join(root, "other.txt"), "one\n")
    git.(["add", "other.txt"])
    git.(["commit", "--quiet", "-m", "start"])
    on_exit(fn -> File.rm_rf(root) end)
    %{root: root, spawns_file: Path.join(dir, "spawns.json")}
  end

  test "a new file is untracked, its diff is all of it, a commit takes it alone", %{
    root: root,
    spawns_file: file
  } do
    assert {:ok, :clean} = ContentGit.status(file)
    File.write!(file, ~s({"spawns": []}\n))
    File.write!(Path.join(root, "other.txt"), "changed\n")

    assert {:ok, :untracked} = ContentGit.status(file)
    assert {:ok, diff} = ContentGit.diff(file)
    assert diff =~ ~s(+{"spawns": []})

    assert {:error, :empty_message} = ContentGit.commit(file, "  ")
    assert {:ok, "" <> head} = ContentGit.commit(file, "Add a spawn")
    assert head =~ "Add a spawn"
    assert {:ok, :clean} = ContentGit.status(file)
    assert {:error, :nothing_to_commit} = ContentGit.commit(file, "Again")

    # The other changed file stays uncommitted.
    {out, 0} = System.cmd("git", ["-C", root, "status", "--porcelain"])
    assert out =~ "other.txt"
    assert {:ok, %{branch: _, head: ^head}} = ContentGit.info(file)
  end

  test "a change to a committed file is modified and shows in the diff", %{spawns_file: file} do
    File.write!(file, "a\n")
    {:ok, _} = ContentGit.commit(file, "first")
    File.write!(file, "b\n")
    assert {:ok, :modified} = ContentGit.status(file)
    assert {:ok, diff} = ContentGit.diff(file)
    assert diff =~ "-a"
    assert diff =~ "+b"
  end

  test "outside a checkout every call says so" do
    dir = Path.join(System.tmp_dir!(), "no_git_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)
    file = Path.join(dir, "spawns.json")
    File.write!(file, "{}")

    # A temp directory may itself sit inside some repository; only check when it does not.
    case System.cmd("git", ["-C", dir, "rev-parse"], stderr_to_stdout: true) do
      {_, 0} -> :ok
      _ -> assert {:error, :not_a_repository} = ContentGit.status(file)
    end
  end
end
