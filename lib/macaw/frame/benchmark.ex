defmodule Macaw.Frame.Benchmark do
  @moduledoc """
  The benchmark harness (spec/12 §6), the core of visualize's `Visualize.Benchmark`:
  what the gates count, measured in time and bytes, so a person can see the trade between
  targets. It reads a clock only through its `clock:` option, so a fake clock makes it
  deterministic (visualize D-39).

  `run/1` times a fixture's render per target after 10 untimed warm-up renders:

  | Option | Default | Meaning |
  |---|---|---|
  | `:fixture` | `"line"` | a fixture's name, a frame document with its deliveries, or a function `(rows, {w, h}, frame) -> scene` |
  | `:rows` | `500` | rows per render, drawn from the fixture's generator |
  | `:iterations` | `100` | timed renders per target |
  | `:size` | `{800, 600}` | the frame's size |
  | `:targets` | the registered ones of `[:svg, :canvas, :binary, :incremental]` | the targets measured |
  | `:clock` | `fn -> System.monotonic_time(:microsecond) end` | a zero-arity monotonic clock in microseconds |

  Its result is `config`, then per target `%{avg_us, renders_per_second, avg_bytes,
  total_ms, reductions}` (`reductions` one render's count in a fresh process), and
  `comparison`: each target's time as a ratio of SVG's (of the first target's when SVG is
  not measured) rounded to two places, the fastest and the smallest per frame. Only the
  targets `Macaw.Draw.Render.targets/0` registers can be measured; the canvas targets join
  with the Frame's live mode.

  **The fixtures** (spec/12 §1.3) are the Frame's own, by name (`Macaw.Frame.Fixtures.frame/0`:
  `"line"`, `"bar"`, `"scatter"`, …; the catalogs' fixtures join them with the catalogs),
  or a frame document with its deliveries: a map of `settings` (`%{"design" => document}`),
  `deliveries`, `bindings` and `schemas`, as a fixture holds them. Either is drawn by the
  Frame (`Macaw.Frame.Value.init/3` and a delivery per slot, in `:socketless` at `:size`), and the
  scene it draws is what each target writes. **Its generator** makes `:rows` rows per slot
  from the slot's delivered rows taken in turn, each pass's times moved on by the rows'
  span, so the time fields keep rising; a stream's frame `n` moves them `n` steps on.

  `stream/1` renders frames for `:duration_ms` (`5000`) per target and answers per target
  `%{frames, fps, rows_per_second, total_bytes, actual_ms}`, `fps = frames /
  max(actual_ms / 1000, 0.001)`. The loop reads the clock once at the start and once per
  iteration, rendering while the reading is under `start + duration_ms`; nothing but
  clock readings enters the elapsed time.

  `format/1` answers fixed-width sections, one per target, then the comparison. A bad
  option is a fault by its key, never a raise.
  """

  alias Macaw.Component.Context
  alias Macaw.Data.Delivery
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render

  @typedoc "One target's timed renders."
  @type measure :: %{
          avg_us: float(),
          renders_per_second: float(),
          avg_bytes: float(),
          total_ms: float(),
          reductions: non_neg_integer()
        }

  @typedoc "`run/1`'s answer: its configuration, a measure per target and the comparison."
  @type result :: %{
          required(:config) => map(),
          required(:comparison) => map(),
          optional(atom()) => measure()
        }

  @typedoc "One target's streamed frames."
  @type stream_measure :: %{
          frames: non_neg_integer(),
          fps: float(),
          rows_per_second: float(),
          total_bytes: non_neg_integer(),
          actual_ms: float()
        }

  @typedoc "`stream/1`'s answer: its configuration and a measure per target."
  @type stream_result :: %{required(:config) => map(), optional(atom()) => stream_measure()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @warmup 10
  @all_targets [:svg, :canvas, :binary, :incremental]
  @t0 ~U[2026-01-01 00:00:00Z]
  @run_keys [:fixture, :rows, :iterations, :size, :targets, :clock]
  @stream_keys [:fixture, :rows, :duration_ms, :size, :targets, :clock]

  @doc "Times a fixture's render per target: `{:ok, result}` or `{:error, faults}`."
  @spec run(keyword()) :: {:ok, result()} | error
  def run(opts \\ []) do
    with {:ok, o} <- options(opts, @run_keys) do
      measures =
        for target <- o.targets, into: %{} do
          {target, measure(o, target)}
        end

      config = %{
        fixture: o.name,
        rows: o.rows,
        iterations: o.iterations,
        size: o.size,
        targets: o.targets
      }

      {:ok,
       measures
       |> Map.put(:config, config)
       |> Map.put(:comparison, comparison(measures, o.targets))}
    end
  end

  defp measure(o, target) do
    scene = o.fixture.(o.rows, o.size, 0)
    for _ <- 1..@warmup, do: render(scene, target)

    start = o.clock.()

    bytes =
      Enum.reduce(1..o.iterations, 0, fn _, acc -> acc + byte_size(render(scene, target)) end)

    total_us = o.clock.() - start

    %{
      avg_us: total_us / o.iterations,
      renders_per_second: o.iterations / max(total_us / 1_000_000, 1.0e-6),
      avg_bytes: bytes / o.iterations,
      total_ms: total_us / 1000,
      reductions: reductions(fn -> render(scene, target) end)
    }
  end

  defp render(scene, target) do
    case Render.to_string(scene, target, []) do
      {:ok, text} -> text
      {:error, _faults} -> ""
    end
  end

  # One render's reductions, in a process of its own so the caller's work is not counted.
  defp reductions(fun) do
    parent = self()
    ref = make_ref()

    {pid, monitor} =
      spawn_monitor(fn ->
        {:reductions, before} = Process.info(self(), :reductions)
        fun.()
        {:reductions, after_} = Process.info(self(), :reductions)
        send(parent, {ref, after_ - before})
      end)

    receive do
      {^ref, count} ->
        Process.demonitor(monitor, [:flush])
        count

      {:DOWN, ^monitor, :process, ^pid, _reason} ->
        0
    after
      60_000 ->
        Process.exit(pid, :kill)
        0
    end
  end

  defp comparison(measures, [first | _] = targets) do
    base = Map.get(measures, :svg, Map.fetch!(measures, first)).avg_us

    %{
      ratios: Map.new(targets, &{&1, Float.round(measures[&1].avg_us / max(base, 1.0e-9), 2)}),
      fastest: Enum.min_by(targets, &measures[&1].avg_us),
      smallest: Enum.min_by(targets, &measures[&1].avg_bytes)
    }
  end

  @doc "Renders frames per target for a fixed duration: `{:ok, stream_result}` or `{:error, faults}`."
  @spec stream(keyword()) :: {:ok, stream_result()} | error
  def stream(opts \\ []) do
    with {:ok, o} <- options(opts, @stream_keys) do
      measures = for target <- o.targets, into: %{}, do: {target, streamed(o, target)}

      config = %{
        fixture: o.name,
        rows: o.rows,
        duration_ms: o.duration_ms,
        size: o.size,
        targets: o.targets
      }

      {:ok, Map.put(measures, :config, config)}
    end
  end

  defp streamed(o, target) do
    start = o.clock.()
    stop = start + o.duration_ms * 1000
    {frames, bytes, last} = frames(o, target, stop, 0, 0)
    actual_ms = (last - start) / 1000
    seconds = max(actual_ms / 1000, 0.001)

    %{
      frames: frames,
      fps: frames / seconds,
      rows_per_second: frames * o.rows / seconds,
      total_bytes: bytes,
      actual_ms: actual_ms
    }
  end

  defp frames(o, target, stop, frames, bytes) do
    reading = o.clock.()

    if reading < stop do
      text = render(o.fixture.(o.rows, o.size, frames), target)
      frames(o, target, stop, frames + 1, bytes + byte_size(text))
    else
      {frames, bytes, reading}
    end
  end

  @doc "A result of `run/1` or `stream/1` as fixed-width text."
  @spec format(result() | stream_result()) :: String.t() | error
  def format(%{config: %{targets: targets} = config} = result) do
    sections =
      for target <- targets, measure = result[target], is_map(measure) do
        lines =
          for {key, value} <- Enum.sort(measure),
              do: "  " <> String.pad_trailing(Atom.to_string(key), 20) <> number(value)

        Enum.join(["#{target}" | lines], "\n")
      end

    header =
      "benchmark: #{config.fixture}, #{config.rows} rows, " <>
        "#{elem(config.size, 0)}x#{elem(config.size, 1)}"

    comparison =
      case result do
        %{comparison: c} ->
          ratios = Enum.map_join(targets, ", ", &"#{&1} #{number(c.ratios[&1])}x")

          bandwidth =
            Enum.map_join(targets, ", ", &"#{&1} #{number(result[&1].avg_bytes * 100)} bytes")

          [
            "comparison\n  fastest             #{c.fastest}\n  smallest            #{c.smallest}" <>
              "\n  time vs svg         #{ratios}\n  100 frames          #{bandwidth}"
          ]

        _stream ->
          []
      end

    Enum.join([header | sections] ++ comparison, "\n\n") <> "\n"
  end

  def format(_result), do: {:error, [{[], {:type, :result}}]}

  defp number(n) when is_integer(n), do: Integer.to_string(n)
  defp number(n) when is_float(n), do: :erlang.float_to_binary(n, decimals: 2)
  defp number(n), do: inspect(n)

  # -- options -----------------------------------------------------------------------------

  defp options(opts, keys) when is_list(opts) do
    defaults = %{
      fixture: "line",
      rows: 500,
      iterations: 100,
      duration_ms: 5000,
      size: {800, 600},
      targets: Enum.filter(@all_targets, &Map.has_key?(Render.targets(), &1)),
      clock: fn -> System.monotonic_time(:microsecond) end
    }

    unknown =
      for item <- opts,
          not match?({key, _} when is_atom(key), item) or elem(item, 0) not in keys,
          do: {[key_of(item)], {:unknown, :option, inspect(key_of(item))}}

    given = for {key, value} <- opts, key in keys, into: %{}, do: {key, value}
    o = Map.merge(Map.take(defaults, keys), given)
    faults = unknown ++ Enum.flat_map(keys, &fault(&1, Map.fetch!(o, &1)))

    case faults do
      [] -> {:ok, o |> Map.put(:name, name(o.fixture)) |> Map.put(:fixture, fixture(o.fixture))}
      faults -> {:error, faults}
    end
  end

  defp options(_opts, _keys), do: {:error, [{[], {:type, :list}}]}

  defp key_of({key, _}), do: key
  defp key_of(other), do: other

  defp fault(:fixture, f) when is_function(f, 3), do: []

  defp fault(:fixture, f) when is_binary(f) do
    case Macaw.Frame.Fixtures.fixture(f) do
      {:ok, _fixture} -> []
      :error -> [{[:fixture], {:unknown, :fixture, inspect(f)}}]
    end
  end

  defp fault(:fixture, %{settings: %{}, deliveries: %{}, bindings: %{}, schemas: %{}}), do: []

  defp fault(:fixture, f) when is_atom(f) and f not in [nil, true, false],
    do: fault(:fixture, Atom.to_string(f))

  defp fault(:fixture, f), do: [{[:fixture], {:unknown, :fixture, inspect(f)}}]

  defp fault(key, n) when key in [:rows, :iterations, :duration_ms] and is_integer(n) and n > 0,
    do: []

  defp fault(key, _n) when key in [:rows, :iterations, :duration_ms],
    do: [{[key], {:type, :positive_integer}}]

  defp fault(:size, {w, h}) when is_number(w) and is_number(h) and w > 0 and h > 0, do: []
  defp fault(:size, _size), do: [{[:size], {:type, :size}}]
  defp fault(:clock, f) when is_function(f, 0), do: []
  defp fault(:clock, _f), do: [{[:clock], {:type, :function}}]

  defp fault(:targets, [_ | _] = targets) do
    for {t, i} <- Enum.with_index(targets),
        not Map.has_key?(Render.targets(), t),
        do: {[:targets, i], {:unknown, :target, inspect(t)}}
  end

  defp fault(:targets, _targets), do: [{[:targets], {:type, :list}}]

  defp name(f) when is_function(f), do: "custom"
  defp name(f) when is_atom(f), do: Atom.to_string(f)
  defp name(%{name: name}) when is_binary(name), do: name
  defp name(%{}), do: "document"
  defp name(f), do: f

  defp fixture(f) when is_function(f, 3), do: f
  defp fixture(f) when is_atom(f), do: fixture(Atom.to_string(f))

  defp fixture(f) when is_binary(f) do
    {:ok, fixture} = Macaw.Frame.Fixtures.fixture(f)
    fixture(fixture)
  end

  defp fixture(%{} = fixture), do: fn rows, size, frame -> scene(fixture, rows, size, frame) end

  # A fixture drawn by the Frame over its generator's rows: the scene its value holds, an
  # empty root where it draws nothing.
  defp scene(fixture, rows, {w, h} = size, frame) do
    {:ok, context} =
      Context.new(
        mode: :socketless,
        instance: "benchmark",
        size: size,
        now: @t0,
        bindings: fixture.bindings,
        schemas: fixture.schemas
      )

    value =
      fixture.deliveries
      |> Enum.sort()
      |> Enum.reduce(Macaw.Frame.init(fixture.settings, context), fn {slot, delivery}, value ->
        Macaw.Frame.Value.delivery(value, slot, generated(delivery, rows, frame))
      end)

    case value.drawing do
      %{scene: %Element{} = scene} -> Element.root(w, h, children: [scene])
      _none -> Element.root(w, h, children: [])
    end
  end

  # `rows` rows from a delivery's own, taken in turn: each pass's times moved on by the
  # rows' span and one step, and frame `frame` moved on by `frame` steps.
  defp generated(%Delivery{} = delivery, rows, frame) do
    case Delivery.rows(delivery) do
      {:ok, [_ | _] = held} ->
        {span, step} = period(held)
        n = length(held)

        for i <- 0..(rows - 1)//1 do
          shift = div(i, n) * (span + step) + frame * step

          case Enum.at(held, rem(i, n)) do
            %{} = row ->
              Map.new(row, fn
                {k, %DateTime{} = t} -> {k, DateTime.add(t, shift, :microsecond)}
                other -> other
              end)

            row ->
              row
          end
        end
        |> Delivery.new!()

      _empty ->
        delivery
    end
  end

  # The span of the rows' times and the step between them, in microseconds.
  defp period(rows) do
    times =
      for row <- rows,
          is_map(row),
          {_k, %DateTime{} = t} <- row,
          do: DateTime.to_unix(t, :microsecond)

    case times do
      [] ->
        {0, 0}

      times ->
        {lo, hi} = Enum.min_max(times)
        {hi - lo, if(length(times) > 1, do: max(div(hi - lo, length(times) - 1), 1), else: 1)}
    end
  end
end
