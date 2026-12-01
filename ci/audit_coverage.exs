# audit_coverage.exs — every mix.lock in the repository is audited (#120). The `audit` job
# of .gitlab-ci.yml runs the family's ci/advisories.exs once per lock: at the root, and in
# each sub-project's directory against that project's own ci/advisories_allowlist.exs.
# This check fails when a tracked mix.lock has no such line, so a new sub-project's lock
# can't go unaudited, as parity/'s did.
#
#   elixir ci/audit_coverage.exs              # exit 1 on any lock the audit job misses
#   elixir ci/audit_coverage.exs --self-test  # planted gaps of each kind must fail
#
# The lines it reads, in the `audit` job's script:
#
#   - elixir ci/advisories.exs                          # the root lock
#   - (cd sub && elixir ../ci/advisories.exs)           # sub/mix.lock, a sub-project's
#
# The subshell keeps the job's working directory at the root for the lines after it. A
# line also fails the check when it names a directory with no lock, climbs back to
# somewhere other than the root, or names a directory with no allowlist.

defmodule AuditCoverage do
  @ci ".gitlab-ci.yml"
  @root_line ~r/^\s*-\s*elixir ci\/advisories\.exs\s*$/
  @sub_line ~r/^\s*-\s*\(cd (\S+) && elixir (\S+)\/ci\/advisories\.exs\)\s*$/

  @doc """
  Every problem, one line each, given the repository's tracked files and the CI
  configuration's text.
  """
  def problems(files, ci_text) do
    locked = files |> Enum.filter(&(Path.basename(&1) == "mix.lock")) |> Enum.map(&dir/1)

    case audit_lines(ci_text) do
      :no_job ->
        ["#{@ci}: no `audit` job"]

      lines ->
        audited = Enum.map(lines, & &1.dir)

        for(
          dir <- locked,
          dir not in audited,
          do: "#{lock(dir)}: not audited; add `#{suggest(dir)}` to the audit job of #{@ci}"
        ) ++ Enum.flat_map(lines, &line_problems(&1, locked, files))
    end
  end

  defp line_problems(%{dir: dir, back: back, text: text}, locked, files) do
    allowlist = in_dir(dir, "ci/advisories_allowlist.exs")

    [
      {dir not in locked, "#{@ci}: `#{text}` audits #{lock(dir)}, which isn't tracked"},
      {back != climb(dir),
       "#{@ci}: `#{text}` runs #{back}/ci/advisories.exs from #{dir}/, not the root's copy (#{climb(dir)})"},
      {allowlist not in files, "#{@ci}: `#{text}` needs #{allowlist}, which isn't tracked"}
    ]
    |> Enum.filter(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  # The audit job's advisories lines, each with the directory it audits; :no_job when the
  # configuration has no `audit:` job. The job runs from its `audit:` line to the next
  # top-level key.
  defp audit_lines(ci_text) do
    lines = String.split(ci_text, "\n")

    case Enum.split_while(lines, &(&1 != "audit:")) do
      {_before, []} ->
        :no_job

      {_before, [_audit | rest]} ->
        rest
        |> Enum.take_while(&(not Regex.match?(~r/^[^\s#]/, &1)))
        |> Enum.flat_map(&advisories_line/1)
    end
  end

  defp advisories_line(line) do
    case {Regex.match?(@root_line, line), Regex.run(@sub_line, line)} do
      {true, _} -> [%{dir: ".", back: ".", text: String.trim(line)}]
      {false, [_, dir, back]} -> [%{dir: Path.relative(dir), back: back, text: String.trim(line)}]
      {false, nil} -> []
    end
  end

  defp dir(lock), do: lock |> Path.dirname() |> Path.relative()
  defp lock(dir), do: in_dir(dir, "mix.lock")
  defp in_dir(".", path), do: path
  defp in_dir(dir, path), do: Path.join(dir, path)
  defp climb("."), do: "."
  defp climb(dir), do: dir |> Path.split() |> Enum.map(fn _ -> ".." end) |> Path.join()
  defp suggest(dir), do: "- (cd #{dir} && elixir #{climb(dir)}/ci/advisories.exs)"

  def main(["--self-test"]), do: AuditCoverage.SelfTest.run()

  def main([]) do
    {listing, 0} = System.cmd("git", ["ls-files"])
    files = String.split(listing, "\n", trim: true)

    case problems(files, File.read!(@ci)) do
      [] ->
        locks = Enum.count(files, &(Path.basename(&1) == "mix.lock"))
        IO.puts("audit coverage OK: the audit job audits all #{locks} mix.lock files")

      problems ->
        Enum.each(problems, &IO.puts/1)
        System.halt(1)
    end
  end
end

defmodule AuditCoverage.SelfTest do
  @root "  - elixir ci/advisories.exs"
  @parity "  - (cd parity && elixir ../ci/advisories.exs)"
  @files ~w(mix.lock ci/advisories_allowlist.exs parity/mix.lock parity/ci/advisories_allowlist.exs)

  defp ci(lines),
    do:
      Enum.join(
        ["stages:", "  - check", "", "audit:", "  script:"] ++
          lines ++ ["", "rules:", "  script:", "    - elixir ci/advisories.exs"],
        "\n"
      )

  # {name, files, ci text, expected problem count}
  defp cases do
    [
      {"both locks audited", @files, ci([@root, @parity]), 0},
      {"parity/mix.lock missed", @files, ci([@root]), 1},
      {"the root lock missed", @files, ci([@parity]), 1},
      {"a line outside the audit job doesn't count", @files,
       String.replace(ci([@root]), "    - elixir ci/advisories.exs", @parity), 1},
      {"no audit job", @files, "stages:\n  - check\n", 1},
      {"a new nested lock missed", @files ++ ~w(bench/mix.lock bench/ci/advisories_allowlist.exs),
       ci([@root, @parity]), 1},
      {"a deeper lock audited", @files ++ ~w(a/b/mix.lock a/b/ci/advisories_allowlist.exs),
       ci([@root, @parity, "  - (cd a/b && elixir ../../ci/advisories.exs)"]), 0},
      {"a line climbing to the wrong place",
       @files ++ ~w(a/b/mix.lock a/b/ci/advisories_allowlist.exs),
       ci([@root, @parity, "  - (cd a/b && elixir ../ci/advisories.exs)"]), 1},
      {"a line naming a directory with no lock", @files,
       ci([@root, @parity, "  - (cd gone && elixir ../ci/advisories.exs)"]), 2},
      {"a sub-project with no allowlist", @files -- ~w(parity/ci/advisories_allowlist.exs),
       ci([@root, @parity]), 1}
    ]
  end

  def run do
    failures =
      for {name, files, text, expected} <- cases(),
          problems = AuditCoverage.problems(files, text),
          length(problems) != expected,
          do: "#{name}: expected #{expected} problems, got #{inspect(problems)}"

    case failures do
      [] ->
        IO.puts("audit_coverage self-test OK (#{length(cases())} cases)")

      failures ->
        Enum.each(failures, &IO.puts(:stderr, "audit_coverage self-test FAILED: #{&1}"))
        System.halt(1)
    end
  end
end

unless Application.get_env(:ci, :ci_no_main), do: AuditCoverage.main(System.argv())
