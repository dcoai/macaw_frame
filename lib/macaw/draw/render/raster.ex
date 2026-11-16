defmodule Macaw.Draw.Render.Raster do
  @moduledoc """
  The raster target (spec/10 §9), copied from visualize's `Visualize.Render.Raster`: the
  package's SVG rasterized to PNG through **resvg run as a port** (visualize D-121,
  D-213). It is the one module that runs resvg, so the rasterizer is replaceable in one
  place, and the one place the package holds a process: a render's own, for one call.

      {:ok, png, []} = Macaw.Draw.Render.Raster.to_png(root, scale: 2, background: "#ffffff")

  **It takes its program and its fonts as options and reads no application environment**
  (spec/06 §1.1), probing the binary's version on every call and caching nothing: no
  `:persistent_term`, no ETS, so a binary replaced in place is read on the next call. A
  render is two port opens, the version probe and the render (spec/12 §5.8).

  | Option | Default | Meaning | Flag |
  |---|---|---|---|
  | `:resvg` | `System.find_executable("resvg")` | the resvg program's path, expanded; a path that names no executable is `:no_rasterizer` | none |
  | `:scale` | `1` | the device pixel ratio, positive | `--zoom` |
  | `:background` | `nil` | a CSS color painted beneath; `nil` transparent | `--background` |
  | `:fonts` | `Macaw.Draw.Render.Fonts.default()` | the font configuration | `--use-fonts-dir`, `--skip-system-fonts`, the `--*-family` flags |
  | `:font_family` | the default theme's font list | the root's `font-family` unless it has one | none |
  | `:timeout` | `30_000` | milliseconds before the render is killed | none |

  Every render passes `--resources-dir` with `System.tmp_dir!/0`. An option of the wrong
  type is `{:error, {:option, key, value}}`, checked before anything else, so it is
  answered whether or not a binary is installed.

  **Input** (§9.1): a `:root` node is rendered in `:literal` resolution and embedded, the
  rules its classes select in a `<style>` (resvg reads a document's `<style>`); a binary
  is an SVG document, embedded the same way, one already embedded taken as given; anything
  else is `:not_a_root`. An SVG holding `var(--` is `:css_references`.

  **Results** (§9.3): `{:ok, png, warnings}`, a warning `{:missing_family, list}` or
  `{:rasterizer, line}` (`warnings/1`), `[]` when there were none; or `:no_rasterizer`,
  `{:rasterizer_version, found, required}`, `:css_references`, `:timeout`,
  `{:rasterizer, message}`, `{:option, key, value}` or `:not_a_root`. There is no bang
  variant: a caller that needs a complete picture matches `{:ok, png, []}`.

  **The port** (§9.5): the SVG goes in on stdin and the PNG out on stdout, no temp file;
  the port is owned by a process of the render's own, linked to the caller and trapping
  exits, so a program that ended before its input was written answers as a failed exit;
  the caller waits in a `receive`, holding no scheduler; the timeout kills the port's
  process group, repeated every 10 ms until the port reports its exit, every wait bounded.
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.{Fonts, SVG}

  # The oldest resvg the raster tests hold on, the CI's pinned release (spec/10 §9.4,
  # spec/14 §6). Moving it moves the CI's pin with it.
  @minimum {0, 48, 1}

  @signature <<137, 80, 78, 71, 13, 10, 26, 10>>

  # `$1` the input's byte count, `$2` the program, the rest its arguments. `head` passes on
  # exactly the input and closes the program's stdin; its stderr joins its stdout.
  @wrapper ~S(n="$1"; b="$2"; shift 2; head -c "$n" | exec "$b" "$@" 2>&1)

  # One round of the timeout's kill: the group `$1` leads, else the pid `$1`.
  @kill ~S(kill -s KILL -- "-$1" 2>/dev/null || kill -s KILL -- "$1" 2>/dev/null)

  # The kill is sent again every `@retry` ms until the port exits; after `@stop_bound` ms
  # the port is closed and its close awaited for at most `@close_bound` ms (D-213).
  @retry 10
  @stop_bound 5_000
  @close_bound 1_000

  # The version probe's own bound.
  @probe_timeout 10_000

  @options [:resvg, :scale, :background, :fonts, :font_family, :timeout]

  @root ~r/<svg\b(?:[^>"']|"[^"]*"|'[^']*')*>/
  @root_family ~r/\sfont-family\s*=|font-family\s*:/
  @missing ~r/^Warning \(in [^)]*\): No match for '(.*)' font-family\.$/

  @typedoc "A warning of a render (spec/10 §9.7)."
  @type warning :: {:missing_family, String.t()} | {:rasterizer, String.t()}

  @typedoc "Why a render produced no PNG (spec/10 §9.3)."
  @type failure ::
          :no_rasterizer
          | {:rasterizer_version, String.t(), String.t()}
          | :css_references
          | :timeout
          | {:rasterizer, String.t()}
          | {:option, atom(), term()}
          | :not_a_root

  @doc """
  The PNG of a root node or an SVG document (spec/10 §9): `to_png/3` with the binary's
  availability read from the options, the `:resvg` path or the `PATH`'s resvg.
  """
  @spec to_png(Element.t() | String.t(), keyword()) ::
          {:ok, binary(), [warning()]} | {:error, failure()}
  def to_png(input, opts \\ []), do: to_png(input, opts, true)

  @doc """
  `to_png/2` with the binary's availability as an argument, the seam a test uses to reach
  the absent branch (spec/10 §9.4): `false` answers `:no_rasterizer` once the options and
  the input are checked.
  """
  @spec to_png(Element.t() | String.t(), keyword(), boolean()) ::
          {:ok, binary(), [warning()]} | {:error, failure()}
  def to_png(input, opts, available) when is_list(opts) and is_boolean(available) do
    with {:ok, options} <- options(opts),
         {:ok, svg} <- svg(input) do
      cond do
        not available -> {:error, :no_rasterizer}
        String.contains?(svg, "var(--") -> {:error, :css_references}
        true -> rasterize(options, svg)
      end
    end
  end

  def to_png(_input, opts, available) when is_list(opts),
    do: {:error, {:option, :available, available}}

  def to_png(_input, opts, _available), do: {:error, {:option, :options, opts}}

  # -- options -----------------------------------------------------------------------------

  defp options(opts) do
    with :ok <- keyword(opts),
         {:ok, resvg} <- check(opts, :resvg, nil, &(is_nil(&1) or is_binary(&1))),
         {:ok, scale} <- check(opts, :scale, 1, &(is_number(&1) and &1 > 0)),
         {:ok, background} <- check(opts, :background, nil, &(is_nil(&1) or is_binary(&1))),
         {:ok, fonts} <- check(opts, :fonts, nil, &fonts?/1),
         {:ok, family} <- check(opts, :font_family, default_family(), &is_binary/1),
         {:ok, timeout} <- check(opts, :timeout, 30_000, &(is_integer(&1) and &1 > 0)) do
      {:ok,
       %{
         resvg: resvg,
         flags: flags(scale, background, fonts || Fonts.default()),
         family: family,
         timeout: timeout
       }}
    end
  end

  defp keyword(opts) do
    case Enum.find(opts, &(not match?({key, _} when key in @options, &1))) do
      nil -> :ok
      {key, value} -> {:error, {:option, key, value}}
      other -> {:error, {:option, :options, other}}
    end
  end

  defp check(opts, key, default, valid?) do
    value = Keyword.get(opts, key, default)
    if valid?.(value), do: {:ok, value}, else: {:error, {:option, key, value}}
  end

  defp fonts?(nil), do: true
  defp fonts?(%Fonts{} = fonts), do: Fonts.faults(fonts) == []
  defp fonts?(_fonts), do: false

  defp default_family, do: Macaw.Layers.Theme.default().font_family

  # The flags of the options (spec/10 §9.2): every render names a resources directory,
  # which also keeps resvg from warning that stdin has none.
  defp flags(scale, background, fonts) do
    [
      "--resources-dir",
      System.tmp_dir!(),
      "--zoom",
      :erlang.float_to_binary(scale * 1.0, [:short])
    ] ++
      if(background, do: ["--background", background], else: []) ++ Fonts.flags(fonts)
  end

  # -- input -------------------------------------------------------------------------------

  # A PNG is a whole document: a root node or the SVG it renders to, self-contained, its
  # classes' rules inside it (spec/10 §9.1).
  defp svg(%Element{type: :root} = root) do
    case SVG.render_node(root, resolve: :literal) do
      {:ok, iodata} -> {:ok, iodata |> IO.iodata_to_binary() |> embed()}
      {:error, _faults} -> {:error, :not_a_root}
    end
  end

  defp svg(svg) when is_binary(svg) do
    if Regex.match?(@root, svg), do: {:ok, embed(svg)}, else: {:error, :not_a_root}
  end

  defp svg(_input), do: {:error, :not_a_root}

  # The fifteen blend words (spec/10 §4.3.19) and the responsive root, the classes
  # `Macaw.Draw` itself writes whose rules are in the Frame's static stylesheet (§3.6).
  @blend_words ~w(multiply screen overlay darken lighten color-dodge color-burn hard-light
                  soft-light difference exclusion hue saturation color luminosity)
  @rules [{"mw-frame-responsive", ".mw-frame-responsive { width: 100%; height: auto; }"}] ++
           for(
             word <- @blend_words,
             do: {"mw-blend-" <> word, ".mw-blend-#{word} { mix-blend-mode: #{word}; }"}
           )

  @doc false
  # The markup with the rules of the classes it uses in a `<style data-mw-sheet="">`, the
  # first child of its first `<svg>`: the classes `Macaw.Draw` writes, each rule once in
  # the sheet's order (spec/10 §9.1, §10.2). Markup with no rule to embed, with no `<svg>`,
  # or already embedded is returned unchanged.
  @spec embed(String.t()) :: String.t()
  def embed(svg) when is_binary(svg) do
    used =
      for [_, value] <- Regex.scan(~r/\sclass="([^"]*)"/, svg),
          class <- String.split(value),
          into: MapSet.new(),
          do: class

    rules = for {class, rule} <- @rules, MapSet.member?(used, class), do: rule

    case {rules, String.contains?(svg, ~s(data-mw-sheet="")),
          Regex.run(@root, svg, return: :index)} do
      {[_ | _], false, [{at, len}]} ->
        split = at + len

        binary_part(svg, 0, split) <>
          ~s(<style data-mw-sheet="">) <>
          Enum.join(rules, " ") <> "</style>" <> binary_part(svg, split, byte_size(svg) - split)

      _unchanged ->
        svg
    end
  end

  # Writes `family` as the root's `font-family` when the root has none, so text that names
  # no family inherits one the configuration resolves (spec/10 §9.7).
  defp with_default(svg, family) do
    case Regex.run(@root, svg, return: :index) do
      [{at, len}] ->
        if Regex.match?(@root_family, binary_part(svg, at, len)) do
          svg
        else
          split = at + 4
          attr = ~s( font-family="#{escape(family)}")
          binary_part(svg, 0, split) <> attr <> binary_part(svg, split, byte_size(svg) - split)
        end

      nil ->
        svg
    end
  end

  defp escape(value) do
    value
    |> String.replace("&", "&amp;")
    |> String.replace("\"", "&quot;")
    |> String.replace("<", "&lt;")
  end

  # -- the render --------------------------------------------------------------------------

  defp rasterize(%{resvg: resvg} = options, svg) do
    case binary(resvg) do
      nil ->
        {:error, :no_rasterizer}

      binary ->
        with :ok <- check_version(binary) do
          args = options.flags ++ ["-", "-c"]

          case run(binary, args, with_default(svg, options.family), options.timeout) do
            {:exit, 0, output} -> result(output)
            {:exit, _status, output} -> {:error, {:rasterizer, message(output)}}
            {:timeout, _os_pid} -> {:error, :timeout}
          end
        end
    end
  end

  # The binary the option names, expanded, when it is an executable; else the `PATH`'s
  # resvg. A path that names nothing is never replaced by the `PATH`'s (spec/10 §9.4).
  defp binary(nil), do: System.find_executable("resvg")

  defp binary(path) do
    expanded = Path.expand(path)
    if File.regular?(expanded), do: System.find_executable(expanded)
  end

  defp result(output) do
    case :binary.split(output, @signature) do
      [text, png] -> {:ok, @signature <> png, warnings(text)}
      [text] -> {:error, {:rasterizer, message(text)}}
    end
  end

  # resvg ends a failure with an `Error: …` line, after its usage text when an argument
  # was refused: the message is that line, else all the text, trimmed.
  defp message(text) do
    text
    |> String.split(["\r\n", "\n"])
    |> Enum.map(&String.trim/1)
    |> Enum.filter(&String.starts_with?(&1, "Error:"))
    |> List.last()
    |> Kernel.||(String.trim(text))
  end

  @doc false
  # The warnings of the text resvg printed before the PNG (spec/10 §9.7): its lines
  # trimmed, blanks dropped, repeats kept once in first-seen order; a missing family as
  # `{:missing_family, list}` with each member's quotes removed, any other line as
  # `{:rasterizer, line}`. resvg's text is not a stable interface; this is the one place
  # it is read.
  @spec warnings(String.t()) :: [warning()]
  def warnings(text) when is_binary(text) do
    text
    |> String.split(["\r\n", "\n"], trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.map(fn line ->
      case Regex.run(@missing, line) do
        [_, list] -> {:missing_family, family_list(list)}
        nil -> {:rasterizer, line}
      end
    end)
  end

  # resvg prints a family list with each name in double quotes and each generic bare,
  # joined by `, `; the warning's list has the quotes removed.
  defp family_list(printed) do
    printed
    |> members([], "", false)
    |> Enum.map(fn member ->
      case Regex.run(~r/^"(.*)"$/s, member) do
        [_, name] -> name
        nil -> member
      end
    end)
    |> Enum.join(", ")
  end

  defp members("", acc, current, _quoted), do: Enum.reverse([String.trim(current) | acc])

  defp members(<<?", rest::binary>>, acc, current, quoted),
    do: members(rest, acc, current <> "\"", not quoted)

  defp members(<<?,, rest::binary>>, acc, current, false),
    do: members(rest, [String.trim(current) | acc], "", false)

  defp members(<<c::utf8, rest::binary>>, acc, current, quoted),
    do: members(rest, acc, current <> <<c::utf8>>, quoted)

  defp members(<<_byte, rest::binary>>, acc, current, quoted),
    do: members(rest, acc, current, quoted)

  # -- the version -------------------------------------------------------------------------

  @doc false
  # Whether `binary`'s version, read from `resvg --version` on this call, is at least the
  # minimum (spec/10 §9.4). Nothing is cached.
  @spec check_version(String.t()) :: :ok | {:error, {:rasterizer_version, String.t(), String.t()}}
  def check_version(binary) do
    {found, version} =
      case run(binary, ["--version"], "", @probe_timeout) do
        {:exit, _status, output} -> parse_version(String.trim(output))
        {:timeout, _os_pid} -> {"", nil}
      end

    if version != nil and version >= @minimum,
      do: :ok,
      else: {:error, {:rasterizer_version, found, minimum()}}
  end

  defp parse_version(found) do
    case Regex.run(~r/^(\d+)\.(\d+)\.(\d+)$/, found) do
      [_ | parts] -> {found, parts |> Enum.map(&String.to_integer/1) |> List.to_tuple()}
      nil -> {found, nil}
    end
  end

  @doc false
  # The minimum supported resvg, pinned here and in the CI together.
  @spec minimum() :: String.t()
  def minimum, do: @minimum |> Tuple.to_list() |> Enum.join(".")

  # -- the port ----------------------------------------------------------------------------

  @doc false
  # The port alone (spec/10 §9.5): `program` with `args`, `input` on its stdin, collected
  # until it exits: `{:exit, status, output}`, `status` the exit status or `:epipe` for a
  # program that ended before its input was written, or `{:timeout, os_pid}` (`nil` for a
  # program already gone) when it has not exited within `timeout` ms, its group then killed
  # with `signal`, the seam a test uses to lose a kill (D-213).
  #
  # The port is owned by a process of the render's own, linked to the caller and trapping
  # exits (D-282): the one place the package traps exits, a process boundary, not a
  # rescue. The caller waits on its monitor, which ends with its answer or its exit, so a
  # defect in it reaches the caller as a crash, never a hang.
  @spec run(String.t(), [String.t()], binary(), pos_integer(), (term() -> :ok)) ::
          {:exit, non_neg_integer() | :epipe, binary()} | {:timeout, pos_integer() | nil}
  def run(program, args, input, timeout, signal \\ &signal/1) do
    caller = self()
    answer = make_ref()

    {pid, monitor} =
      Process.spawn(
        fn ->
          Process.flag(:trap_exit, true)
          send(caller, {answer, render(caller, program, args, input, timeout, signal)})
        end,
        [:link, :monitor]
      )

    receive do
      {^answer, result} ->
        Process.demonitor(monitor, [:flush])
        # A caller that traps exits may already hold the link's normal exit.
        Process.unlink(pid)

        receive do
          {:EXIT, ^pid, :normal} -> :ok
        after
          0 -> :ok
        end

        result

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        exit(reason)
    after
      timeout + @stop_bound + 2 * @close_bound ->
        # The render's own bounds have all passed: its process is ended with it.
        Process.unlink(pid)
        Process.exit(pid, :kill)
        {:timeout, nil}
    end
  end

  defp render(caller, program, args, input, timeout, signal) do
    port =
      Port.open({:spawn_executable, "/bin/sh"}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :hide,
        args: ["-c", @wrapper, "sh", Integer.to_string(byte_size(input)), program | args]
      ])

    os_pid = os_pid(port)
    timer = :erlang.start_timer(timeout, self(), :raster_timeout)
    # A message, which a port already closed drops, where `Port.command/2` raises.
    send(port, {self(), {:command, input}})

    collect(
      %{port: port, os_pid: os_pid, caller: caller, bound: timeout + @close_bound},
      timer,
      signal,
      []
    )
  end

  # A program that exited before it was asked for its pid has a closed port, and its exit
  # status is already among the port's messages; there is no pid to kill.
  defp os_pid(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, os_pid} -> os_pid
      nil -> nil
    end
  end

  defp collect(%{port: port, os_pid: os_pid, caller: caller} = run, timer, signal, acc) do
    receive do
      {^port, {:data, data}} ->
        collect(run, timer, signal, [acc | data])

      {^port, {:exit_status, status}} ->
        {:exit, status, IO.iodata_to_binary(acc)}

      # The program exited before its input was written (D-282).
      {:EXIT, ^port, :epipe} ->
        {:exit, :epipe, IO.iodata_to_binary(acc)}

      {:EXIT, ^caller, reason} ->
        exit(reason)

      {:timeout, ^timer, :raster_timeout} ->
        stop(port, os_pid, signal)
        {:timeout, os_pid}
    after
      # The timer's message is the bound; this one is a defect's.
      run.bound ->
        stop(port, os_pid, signal)
        {:timeout, os_pid}
    end
  end

  # Kills the render until the port reports its exit, every `@retry` ms, and gives up at
  # the stop bound by closing the port (spec/10 §9.5, D-213). A kill can land on nothing:
  # the pid is reported once the child is forked, before it calls `setsid`, so a later
  # round reaches the group an earlier one missed. The exit is looked for before each
  # round, so a render that already ended is never signaled. The bounds are timers, so no
  # clock is read and output arriving cannot stretch a wait.
  defp stop(port, os_pid, signal) do
    deadline = :erlang.start_timer(@stop_bound, self(), :stop_bound)
    stopped = kill(port, os_pid, signal, deadline)
    :erlang.cancel_timer(deadline)
    stopped
  end

  defp kill(port, os_pid, signal, deadline) do
    cond do
      exited?(port, nil, deadline) == :exited ->
        :ok

      # No pid: the program had exited before it was asked, and its exit is awaited.
      os_pid == nil ->
        if exited?(port, :infinity, deadline) == :exited, do: :ok, else: close(port)

      true ->
        :ok = signal.(os_pid)
        retry = :erlang.start_timer(@retry, self(), :retry)

        case exited?(port, retry, deadline) do
          :exited -> :ok
          :retry -> kill(port, os_pid, signal, deadline)
          :deadline -> close(port)
        end
    end
  end

  # Whether the port reports its exit before the retry timer (`nil`: now) or the deadline,
  # its output dropped.
  defp exited?(port, retry, deadline) do
    wait = if retry == nil, do: 0, else: @stop_bound

    receive do
      {^port, {:data, _}} -> exited?(port, retry, deadline)
      {^port, {:exit_status, _}} -> :exited
      {:EXIT, ^port, :epipe} -> :exited
      {:timeout, ^retry, :retry} -> :retry
      {:timeout, ^deadline, :stop_bound} -> :deadline
    after
      wait -> if retry == nil, do: :waiting, else: :deadline
    end
  end

  # Closes a port whose program did not exit, and waits a bounded time for the close.
  defp close(port) do
    send(port, {self(), :close})
    bound = :erlang.start_timer(@close_bound, self(), :close_bound)

    closed = closed(port, bound)
    :erlang.cancel_timer(bound)
    closed
  end

  defp closed(port, bound) do
    receive do
      {^port, {:data, _}} -> closed(port, bound)
      {^port, :closed} -> :ok
      {^port, {:exit_status, _}} -> :ok
      {:EXIT, ^port, _reason} -> :ok
      {:timeout, ^bound, :close_bound} -> :ok
    after
      @close_bound -> :ok
    end
  end

  @doc false
  # One round of the kill (spec/10 §9.5): `SIGKILL` to the process group `os_pid` leads,
  # and when no such group exists yet, to `os_pid` itself. The port's `sh` leads its own
  # group once OTP's `setsid` has run, and `head` and the program are in it: one signal to
  # the group ends all three, where closing the port would leave the program running.
  @spec signal(pos_integer()) :: :ok
  def signal(os_pid) when is_integer(os_pid) do
    {_, _} = System.cmd("/bin/sh", ["-c", @kill, "sh", Integer.to_string(os_pid)])
    :ok
  end
end
