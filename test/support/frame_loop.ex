defmodule Macaw.Frame.Test.FrameLoop do
  @moduledoc """
  The live workload (spec/12 §5.5), the Frame-side half of visualize's
  `Visualize.Test.FrameLoop`: one full-width Frame (a 1,140 px plot, resolution `1`) over
  a slot holding a sliding window of rows in chunks, fed one chunk a frame.

  The rows are three columns: `t` (a time one second apart, held as integer microseconds,
  the window field), and the floats `v` and `w`. The holding is a `Macaw.Data.Table` of
  whole chunks; each frame appends a chunk of the next rows and trims the oldest, so the
  holding stays the same size and every chunk but the newest is the one held before, as
  a source's merge and trim keep it.

  The loop's two halves are kept apart, so a count holds the Frame's alone:

    * `frame/1` is the host's half, which `macaw_live` 07 pins: the merge and trim, and,
      for `"dashboard"`, the reduction to the slot's derived budget (`4 × w` rows, M4 at
      the plot's width, as the host's reducer serves it). It answers the delivery;
    * `draw/3` is the Frame's half, which this package pins: `delivery/3` of it, then the
      render, every layer SVG (spec/10 §2.7).

  The charts, by name: `"dashboard"` (a line at the derived budget), `"line"`, `"area"`
  and `"point"` (the whole window drawn, the design's budget the rows), `"lttb"` and
  `"m4"` (a line whose data steps reduce the whole window to the plot: `lttb` with `n:
  "plot"`, `m4` with `width: "plot"`). The module reads no clock: a benchmark times
  `draw/3` (spec/12 §1.1).
  """

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Context}
  alias Macaw.Data.{Delivery, Operations, Schema, Table}
  alias Macaw.Frame.Value

  @charts ["dashboard", "line", "area", "point", "lttb", "m4"]
  @t0 ~U[2026-01-01 00:00:00Z]
  @plot 1_140
  @margin %{top: 10, right: 20, bottom: 30, left: 40}
  @size {@plot + 60, 300}

  @typedoc "A running loop: the Frame's value, its holding and where the next chunk starts."
  @type t :: %{
          chart: String.t(),
          value: Value.t(),
          holding: Table.t(),
          next: non_neg_integer(),
          rows: pos_integer(),
          chunk: pos_integer(),
          frames: non_neg_integer(),
          declarations: Macaw.Component.Declarations.t()
        }

  @doc "The charts a loop runs."
  @spec charts() :: [String.t(), ...]
  def charts, do: @charts

  @doc "The plot's width in pixels."
  @spec plot() :: pos_integer()
  def plot, do: @plot

  @doc "The slot's schema: `t` the window field."
  @spec schema() :: Schema.t()
  def schema do
    Schema.new!(%{
      "t" => %{type: :time, window: true},
      "v" => %{type: :number},
      "w" => %{type: :number}
    })
  end

  @doc """
  A loop over `chart`, its Frame initialized and given the first holding. Options: `rows:`
  held (`50_000`), `chunk:` rows a frame (`1_000`).
  """
  @spec start(String.t(), keyword()) :: t()
  def start(chart, opts \\ []) when chart in @charts do
    rows = Keyword.get(opts, :rows, 50_000)
    chunk = Keyword.get(opts, :chunk, 1_000)

    holding =
      0
      |> Range.new(rows - 1, chunk)
      |> Enum.map(&chunk(&1, chunk))
      |> Enum.reduce(fn next, acc ->
        {:ok, joined} = Table.append(acc, next)
        joined
      end)

    loop = %{
      chart: chart,
      value: nil,
      holding: holding,
      next: rows,
      rows: rows,
      chunk: chunk,
      frames: 0,
      declarations: nil
    }

    settings = %{"design" => design(chart, rows)}
    # The host derives the declarations when the settings change, never per frame.
    {:ok, declarations} = Component.declarations(Macaw.Frame, settings)
    value = Macaw.Frame.init(settings, context())
    {value, _markup} = draw(value, delivery(loop), declarations)
    %{loop | value: value, declarations: declarations}
  end

  @doc """
  The host's half of one frame: a chunk of the next rows appended, the oldest trimmed.
  `{delivery, loop}`, the delivery the Frame is handed; the loop's value is not moved.
  """
  @spec frame(t()) :: {Delivery.t(), t()}
  def frame(%{} = loop) do
    {:ok, joined} = Table.append(loop.holding, chunk(loop.next, loop.chunk))
    holding = Table.trim(joined, loop.chunk)
    loop = %{loop | holding: holding, next: loop.next + loop.chunk, frames: loop.frames + 1}
    {delivery(loop), loop}
  end

  @doc """
  The Frame's half of a frame: `delivery/3` of `delivery`, then the render with the
  host's `declarations`. `{value, markup}`.
  """
  @spec draw(Value.t(), Delivery.t(), Macaw.Component.Declarations.t()) ::
          {Value.t(), String.t()}
  def draw(%Value{} = value, %Delivery{} = delivery, declarations) do
    value = Value.delivery(value, "s", delivery)
    {value, render(value, declarations)}
  end

  @doc "A whole frame, both halves: the loop with its value moved, and the markup."
  @spec step(t()) :: {t(), String.t()}
  def step(%{} = loop) do
    {delivery, loop} = frame(loop)
    {value, markup} = draw(loop.value, delivery, loop.declarations)
    {%{loop | value: value}, markup}
  end

  # The holding as the host hands it: whole, or reduced by M4 to the derived budget.
  defp delivery(%{chart: "dashboard", holding: holding}) do
    node = %{"op" => "m4", "fields" => ["t", "v"], "width" => @plot}
    {:ok, reduced} = Operations.apply(Operations.registry(), [node], holding, %{})
    Delivery.new!(reduced, served: [reduced_with: {"m4", @plot}])
  end

  defp delivery(%{holding: holding}), do: Delivery.new!(holding)

  @doc "The Frame's markup in `:live` with the host's `declarations`, as a page renders it."
  @spec render(Value.t(), Macaw.Component.Declarations.t()) :: String.t()
  def render(%Value{} = value, declarations) do
    {:ok, assigns} =
      Assigns.new(
        context: value.context,
        settings: value.settings,
        declarations: declarations,
        drawn: :live,
        deliveries: %{},
        value: value
      )

    assigns
    |> then(&Macaw.Frame.render(:content, &1))
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  defp context do
    {:ok, context} =
      Context.new(
        mode: :live,
        instance: "live",
        size: @size,
        now: @t0,
        bindings: %{"s" => %{"t" => "t", "v" => "v", "w" => "w"}},
        schemas: %{"s" => schema()}
      )

    context
  end

  @doc "The chart's frame document; `rows` its budget where the whole window is drawn."
  @spec design(String.t(), pos_integer()) :: map()
  def design(chart, rows) when chart in @charts do
    %{
      meta: %{name: chart},
      slots: %{"s" => %{fields: ["t", "v", "w"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: @margin,
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear}},
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}]
        }
      },
      layers: [layer(chart)]
    }
    |> budgeted(chart, rows)
  end

  defp budgeted(design, "dashboard", _rows), do: design
  defp budgeted(design, _chart, rows), do: Map.put(design, :budget, rows)

  defp layer("dashboard"), do: line("s")
  defp layer("line"), do: line("s")
  defp layer("area"), do: %{kind: "area", data: "s", channels: %{"x" => "t", "y" => "v"}}
  defp layer("point"), do: %{kind: "circle", data: "s", channels: %{"x" => "t", "y" => "v"}}
  defp layer("lttb"), do: line(steps(%{op: "lttb", fields: ["t", "v"], n: "plot"}))
  defp layer("m4"), do: line(steps(%{op: "m4", fields: ["t", "v"], width: "plot"}))

  defp line(data), do: %{kind: "line", data: data, channels: %{"x" => "t", "y" => "v"}}
  defp steps(step), do: %{slot: "s", steps: [step]}

  # One chunk of the rows from `from`, one second apart.
  defp chunk(from, count) do
    {:ok, table} =
      Table.new([
        {"t", :time, for(i <- from..(from + count - 1)//1, do: DateTime.add(@t0, i))},
        {"v", :number, for(i <- from..(from + count - 1)//1, do: v(i))},
        {"w", :number, for(i <- from..(from + count - 1)//1, do: :math.cos(i / 97) * 5)}
      ])

    table
  end

  defp v(i), do: :math.sin(i / 40) * 10 + rem(i * 7919, 13)
end
