defmodule Macaw.Frame.Render.Strip do
  @moduledoc """
  The rows a scroll's strip draws (spec/10 §4.9, spec/12 §5.2), the table half of
  visualize's `Visualize.Backend.CanvasIncremental.filter_to_regions/3`: `Macaw.Draw` reads
  columns, never a table (macaw_draw spec/06 §1.1), so the Frame reads a layer's two pixel columns,
  asks `Macaw.Draw.Render.Incremental.filter_to_regions/2` which rows lie in the strip,
  and keeps those rows of its table by index, from the packed columns, never row by row
  (spec/12 §3). A tick therefore carries its strip, not its window.
  """

  alias Macaw.Data.Table
  alias Macaw.Data.Table.Subset
  alias Macaw.Frame.Columns
  alias Macaw.Draw.Render.Incremental

  @doc """
  The rows of `table` whose pixel position, the columns `{x, y}` (already scaled), lies
  inside one of `regions`, bounds inclusive, with `neighbors:` (`0` by default) rows kept
  either side of each run so a line reaches into the strip from outside it.

      iex> table = Macaw.Data.Table.new!([{"px", :number, [10, 790, 795]}, {"py", :number, [20, 300, 700]}])
      iex> kept = Macaw.Frame.Render.Strip.filter_to_regions(table, [{780.0, 0.0, 20.0, 600.0}], {"px", "py"})
      iex> Macaw.Data.Table.column(kept, "px")
      [790]
  """
  @spec filter_to_regions(Table.t(), [Incremental.region()], {String.t(), String.t()}, keyword()) ::
          Table.t() | {:error, [Macaw.Base.Fault.t()]}
  def filter_to_regions(table, regions, columns, opts \\ [])

  def filter_to_regions(%Table{} = table, regions, {x, y}, opts)
      when is_binary(x) and is_binary(y) and is_list(opts) do
    xs = Columns.read(table, x)
    ys = Columns.read(table, y)

    case Incremental.filter_to_regions({xs, ys}, regions) do
      kept when is_list(kept) ->
        n = Keyword.get(opts, :neighbors, 0)
        last = length(xs) - 1

        indexes =
          kept
          |> Enum.flat_map(&Enum.to_list(max(&1 - n, 0)..min(&1 + n, last)//1))
          |> Enum.uniq()
          |> Enum.sort()

        table |> Subset.ready() |> Subset.at(indexes)

      {:error, faults} ->
        {:error, faults}
    end
  end

  def filter_to_regions(table, regions, columns, opts) do
    faults =
      for {ok?, at, type} <- [
            {is_struct(table, Table), [], :table},
            {is_list(regions), [1], :list},
            {match?({a, b} when is_binary(a) and is_binary(b), columns), [2], :columns},
            {is_list(opts), [3], :list}
          ],
          not ok?,
          do: {at, {:type, type}}

    {:error, faults}
  end
end
