defmodule Macaw.Frame.Test.Grid do
  @moduledoc """
  The band × band grid of keyed items the move budget is held on (spec/12 §5.1), copied
  from visualize's `Visualize.Components.ChartCostTest` grid: a board as a host draws a
  game, one `rect` per cell on two band scales, its fill read from the cell's state through
  a color scale, a stroke and a fill transition from the design's `cell` style, a count on
  some cells drawn by a `text` layer over the cells that hold one, and a declared click
  (`cell_click`) whose template is the keyboard's readout, shown on no hover.

  A board of `rows × cols` cells is `cols * 24 + 8` by `rows * 24 + 8` pixels, its plot
  inset 4 pixels, every cell 24 pixels square. A board with its first third of rows and
  columns open (`open/2`) is the position before a move; the move opens the last cell, so
  one cell's state changes and nothing else (`move/2`).

  **The move** (§5.1) is the Frame's `delivery/3` with the next state's rows, then its
  render (`:live`); `wire/2` is what a keyed render sends for it (§5.1's bytes, spec/10
  §6).
  """

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Context}
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.Value

  @now ~U[2026-01-01 00:00:00Z]

  @doc "The 50 × 50 board and the 16 × 30 one (§5.1): `{rows, cols}`."
  @spec sizes() :: [{pos_integer(), pos_integer()}]
  def sizes, do: [{50, 50}, {16, 30}]

  @doc "The board's frame document (spec/02), visualize's grid design restated."
  @spec design(pos_integer(), pos_integer()) :: map()
  def design(rows, cols) do
    %{
      meta: %{name: "board"},
      slots: %{
        "cells" => %{
          fields: ["row", "col", "state", "count"],
          requires: %{"row" => [:identity], "col" => [:identity]}
        }
      },
      styles: %{
        "cell" => %{
          stroke: %{color: :background, width: 2},
          transition: %{fill: %{duration: 180}}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: 4, right: 4, bottom: 4, left: 4},
          scales: %{
            "x" => %{kind: :band, domain: names(0..(cols - 1))},
            "y" => %{kind: :band, domain: names((rows - 1)..0//-1)},
            "color" => %{kind: :ordinal, domain: ["hidden", "open"], range: [:neutral, :good]}
          }
        }
      },
      layers: [
        %{
          kind: "rect",
          id: "cells",
          data: "cells",
          channels: %{
            "x0" => "col",
            "x1" => "col",
            "y0" => "row",
            "y1" => "row",
            "value" => "state"
          },
          style: ["cell"],
          tooltip: %{
            fields: ["state", "count"],
            template: "{state} {count}",
            event: "cell_click",
            show: false
          }
        },
        %{
          kind: "text",
          id: "counts",
          data: %{
            slot: "cells",
            steps: [%{op: "filter", field: "count", test: :present}]
          },
          channels: %{"x" => "col", "y" => "row", "value" => "count"},
          style: %{fill: :text}
        }
      ]
    }
  end

  defp names(range), do: Enum.map(range, &Integer.to_string/1)

  @doc "The board's schema: `row` and `col` its identity, `state` a category, `count` a number."
  @spec schema() :: Schema.t()
  def schema do
    Schema.new!(%{
      "row" => %{type: :category, identity: true},
      "col" => %{type: :category, identity: true},
      "state" => %{type: :category, values: ["hidden", "open"]},
      "count" => %{type: :number}
    })
  end

  @doc "The cells open before the move: the first third of rows and of columns."
  @spec open(pos_integer(), pos_integer()) :: MapSet.t()
  def open(rows, cols),
    do: MapSet.new(for r <- 0..(div(rows, 3) - 1), c <- 0..(div(cols, 3) - 1), do: {r, c})

  @doc "The board's rows with the cells of `open` open, a count on every fifth of them."
  @spec cells(pos_integer(), pos_integer(), MapSet.t()) :: [map()]
  def cells(rows, cols, open) do
    for r <- 0..(rows - 1), c <- 0..(cols - 1) do
      open? = MapSet.member?(open, {r, c})
      count = if open? and rem(r + c, 5) == 0, do: rem(r * c, 8) + 1

      %{
        "row" => Integer.to_string(r),
        "col" => Integer.to_string(c),
        "state" => if(open?, do: "open", else: "hidden"),
        "count" => count
      }
    end
  end

  @doc """
  A move on a `rows × cols` board: `{before, now}`, the deliveries of the position before
  it and after it, which opens the last cell. Each holds its rows packed, as a source
  delivers them (spec/05 §4.2): packing is the source's work, not the move's, as
  visualize counted `drawn/4` over a chart already applied.
  """
  @spec move(pos_integer(), pos_integer()) :: {Delivery.t(), Delivery.t()}
  def move(rows, cols) do
    open = open(rows, cols)

    {packed(cells(rows, cols, open)),
     packed(cells(rows, cols, MapSet.put(open, {rows - 1, cols - 1})))}
  end

  defp packed(rows) do
    {:ok, table} =
      Table.from(rows, types: %{"row" => :category, "col" => :category, "state" => :category})

    Delivery.new!(table)
  end

  @doc "The board's context: `:live` at its pixel size, its slot bound role for role."
  @spec context(pos_integer(), pos_integer(), keyword()) :: Context.t()
  def context(rows, cols, opts \\ []) do
    {:ok, context} =
      Context.new(
        Keyword.merge(
          [
            mode: :live,
            instance: "board",
            size: {cols * 24 + 8, rows * 24 + 8},
            now: @now,
            bindings: %{"cells" => Map.new(~w(row col state count), &{&1, &1})},
            schemas: %{"cells" => schema()}
          ],
          opts
        )
      )

    context
  end

  @doc """
  The board's settings: its design, its cells' layer drawn on `render` when one is given
  (`:svg`, `:canvas`, `:binary`, spec/10 §2.7), else on the target its budget picks.
  """
  @spec settings(pos_integer(), pos_integer(), atom() | nil) :: map()
  def settings(rows, cols, render \\ nil)
  def settings(rows, cols, nil), do: %{"design" => design(rows, cols)}

  def settings(rows, cols, render) do
    design = update_in(design(rows, cols), [:layers, Access.at(0)], &Map.put(&1, :render, render))
    %{"design" => design}
  end

  @doc """
  The Frame holding the position before the move: initialized and given the first
  delivery, as a page holds it when the move arrives. Answers `{value, now}`, the
  delivery the move brings.
  """
  @spec before(pos_integer(), pos_integer(), keyword()) :: {Value.t(), Delivery.t()}
  def before(rows, cols, opts \\ []) do
    {before, now} = move(rows, cols)
    # `render:` is the cells' layer's target (`settings/3`); every other option the context's.
    {render, opts} = Keyword.pop(opts, :render)

    value =
      rows
      |> settings(cols, render)
      |> Macaw.Frame.init(context(rows, cols, opts))
      |> Value.delivery("cells", before)

    {value, now}
  end

  @doc """
  The board's declarations, which a host derives when its settings change and holds
  between renders (spec/01 §2.2): never part of a move.
  """
  @spec declarations(Value.t()) :: Macaw.Component.Declarations.t()
  def declarations(%Value{} = value) do
    {:ok, declarations} = Component.declarations(Macaw.Frame, value.settings)
    declarations
  end

  @doc """
  One move (§5.1): the delivery of `now`, then the render with the host's `declarations`.
  `{value, markup}`.
  """
  @spec moved(Value.t(), Delivery.t(), Macaw.Component.Declarations.t()) ::
          {Value.t(), String.t()}
  def moved(%Value{} = value, %Delivery{} = now, declarations) do
    value = Value.delivery(value, "cells", now)
    {value, render(value, declarations)}
  end

  @doc "The Frame's markup for `value` in its context's mode, as a page renders it."
  @spec render(Value.t(), Macaw.Component.Declarations.t() | nil) :: String.t()
  def render(%Value{} = value, declarations \\ nil) do
    declarations = declarations || declarations(value)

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

  @doc """
  What a keyed render sends for a move from `before` to `now` (§5.1; spec/10 §6), JSON as
  the socket carries it. The render is cut into its parts, every tag and every text
  between tags one part, keyed as spec/10 §6 keys a segment: a drawn item by its key in the
  drawing (`data-mw-item`), any other part by a hash of its text and its repetition, so a
  part keeps its key when one before it comes or goes. The answer is the parts of `now`
  whose key `before` did not hold with the same text, `{key: text}`, so a drawing re-sent
  whole sends every part. LiveView's own diff of a keyed comprehension is the parity
  project's to measure (spec/12 §7), since this package takes no dependency on LiveView.
  """
  @spec wire(String.t(), String.t()) :: String.t()
  def wire(before, now) when is_binary(before) and is_binary(now) do
    held = before |> parts() |> Map.new()

    now
    |> parts()
    |> Enum.reject(fn {key, text} -> Map.get(held, key) == text end)
    |> Map.new()
    |> JSON.encode!()
  end

  @doc """
  What a live page sends for a move (§5.1, macaw_frame#63), the binary stream counted:
  `{diff, frames}`, the keyed diff (`wire/2`) of the Frame's render followed by the cell's
  stream element (`Macaw.Frame.Test.Stream`), and the binary frames that carry each
  changed segment's bytes with the channel joined. `before` is the value and markup of
  the first render, whose stream element carries every segment in Base64.
  """
  @spec live({Value.t(), String.t()}, {Value.t(), String.t()}) :: {String.t(), [binary()]}
  def live({%Value{} = before, first}, {%Value{} = now, markup}) do
    alias Macaw.Frame.Test.Stream
    {held_token, _} = drawing = Macaw.Frame.segments(before)
    held = Stream.first(drawing)
    {token, _} = moved = Macaw.Frame.segments(now)
    {entries, frames} = Stream.carry(held, moved)

    diff =
      wire(
        first <> Stream.element("board", held_token, held),
        markup <> Stream.element("board", token, entries)
      )

    {diff, Stream.frames("board", frames)}
  end

  @doc "The first render of `value` as a live page sends it: its markup and stream element, every segment in Base64."
  @spec first(Value.t(), String.t()) :: String.t()
  def first(%Value{} = value, markup) do
    {token, _} = drawing = Macaw.Frame.segments(value)

    markup <>
      Macaw.Frame.Test.Stream.element("board", token, Macaw.Frame.Test.Stream.first(drawing))
  end

  @doc "The keyed parts of a render, `{key, text}` in order (`wire/2`)."
  @spec parts(String.t()) :: [{String.t(), String.t()}]
  def parts(markup) do
    ~r/<[^>]*>|[^<]+/
    |> Regex.scan(markup)
    |> List.flatten()
    |> Enum.map_reduce(%{}, fn text, seen ->
      case Regex.run(~r/data-mw-item="([^"]+)"/, text, capture: :all_but_first) do
        [item] ->
          {{"item:" <> item, text}, seen}

        nil ->
          hash = text |> :erlang.phash2() |> Integer.to_string(36)
          n = Map.get(seen, hash, 0) + 1
          {{"part:#{hash}##{n}", text}, Map.put(seen, hash, n)}
      end
    end)
    |> elem(0)
  end
end
