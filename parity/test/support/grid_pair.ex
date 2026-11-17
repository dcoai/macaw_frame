defmodule Macaw.Frame.Parity.GridPair do
  @moduledoc """
  The grid of spec/12 §5.1 on both sides: macaw_frame's `Macaw.Frame.Test.Grid` and the
  visualize design that draws the same board, written by hand from it (visualize's own
  `Visualize.Components.ChartCostTest` board, its state's fill read through a color
  scale as the Frame's is). The move opens the last cell on both.
  """

  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.Test.Grid

  @empty %{cache: %{}, text_cache: %{}, points_cache: %{}}

  @doc "visualize's board of `rows × cols`."
  @spec design(pos_integer(), pos_integer()) :: map()
  def design(rows, cols) do
    names = fn range -> Enum.map(range, &Integer.to_string/1) end

    %{
      version: 3,
      meta: %{name: "board"},
      sources: %{
        cells: %{
          fields: [:row, :col, :state, :count],
          requires: %{row: [:identity], col: [:identity]}
        }
      },
      styles: %{
        cell: %{stroke: %{color: :background, width: 2}, transition: %{fill: %{duration: 180}}}
      },
      frames: %{
        main: %{
          kind: :cartesian,
          margin: %{top: 4, right: 4, bottom: 4, left: 4},
          scales: %{
            x: %{kind: :band, domain: names.(0..(cols - 1))},
            # visualize places a band's first value at the top of `y`, macaw_frame at its
            # bottom (spec/06): the reversed domain the Frame's board declares is this one.
            y: %{kind: :band, domain: names.(0..(rows - 1))},
            color: %{kind: :ordinal, domain: ["hidden", "open"], range: [:neutral, :good]}
          }
        }
      },
      marks: [
        %{
          type: :rect,
          id: :cells,
          data: :cells,
          channels: %{x0: :col, x1: :col, y0: :row, y1: :row, value: :state},
          style: [:cell],
          tooltip: %{
            fields: [:state, :count],
            template: "{state} {count}",
            event: :cell_click,
            show: false
          }
        },
        %{
          type: :text,
          id: :counts,
          data: %{source: :cells, transforms: [%{op: :filter, field: :count, test: :present}]},
          channels: %{x: :col, y: :row},
          label: %{text: [{:field, :count}], anchor: :middle},
          style: %{fill: :text}
        }
      ]
    }
  end

  @doc "visualize's chart of the board before and after the move: `{before, now}`."
  @spec applied(pos_integer(), pos_integer()) :: {term(), term()}
  def applied(rows, cols) do
    open = Grid.open(rows, cols)
    {applied(rows, cols, open), applied(rows, cols, MapSet.put(open, {rows - 1, cols - 1}))}
  end

  defp applied(rows, cols, open) do
    schema = Grid.schema()

    {:ok, applied} =
      Visualize.Chart.apply(design(rows, cols),
        sources: %{
          cells: Delivery.new!(Grid.cells(rows, cols, open), schema: Schema.version(schema))
        },
        schemas: Schema.Cache.new([{:cells, schema}]),
        size: {cols * 24 + 8, rows * 24 + 8}
      )

    applied
  end

  @doc """
  visualize's move counted as its cost test counts it: `drawn/4` of the board after the
  move, its caches the drawing's before it. Answers the function to count.
  """
  @spec drawn(pos_integer(), pos_integer()) :: (-> map())
  def drawn(rows, cols) do
    {before, now} = applied(rows, cols)
    component = Visualize.Components.Chart
    first = component.drawn(before, [], :svg, @empty)
    last = Map.merge(@empty, Map.take(first, Map.keys(@empty)))
    fn -> component.drawn(now, [], :svg, last) end
  end
end
