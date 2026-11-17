defmodule Macaw.Frame.Summary.Table do
  @moduledoc """
  The data-table fallback of a realized Frame (spec/11 §4), copied from visualize's
  `Visualize.Chart.Summary.Table`: the rows each data layer draws, one `<table>` per
  layer, each value written as the summary writes it (§2.4), for the Frame's markup to
  place **beside** its root, never inside it, visually hidden and still read.
  `Macaw.Frame.Summary.table/2` is its public face.

  - **Each table** has a `<caption>` (the summary's name, then `: <slot>` when there are
    several tables, then `(the first n of m rows)` when cut short), a header row of
    `<th scope="col">` cells named by field (the field's schema label where its slot has
    one) and a row of cells per row; an absent value is an empty cell, all text escaped.
  - **The columns** of a stacked layer are its series, its position field and its value;
    of a layout, the fields its inline label reads and the field it is sized by; of
    parallel coordinates, the polyline's `id`, its `dimension` and the reading the
    `parallel` step placed; of a diagram's items (spec/13 §7.3: a layered graph's nodes
    and edges, a sequence's messages, a Gantt chart's tasks, a timeline's events), the
    item's own fields among `id`, `source`, `target`, `from`, `to`, `label`, `kind`,
    `section`, `period`, `t`, `start` and `end`, whether or not the layer is a data
    layer; of any
    other layer, the fields its label reads, then its channels' fields in the order
    `series`, `x`, `x0`, `x1`, `y`, `y0`, `y1`, `angle`, `r`, `start`, `end`, `inner`,
    `outer`, `value`, `median`, a channel only when it reads through a scale (or a
    geographic frame's projection) or is a series or a share. A layer with no column has
    no table, and a layer whose table repeats another's is left out.
  - **It reads the delivery's packed columns**, only the rows it shows, through
    `Macaw.Frame.Columns.read/3` with a window, never a row through
    `Macaw.Data.Table.get/2`; at most `limit:` rows a table (`1000`).
  """

  alias Macaw.Component.Context
  alias Macaw.Frame.{Columns, Summary, Value}
  alias Macaw.Frame.Summary.{Diagram, Layers}

  @limit 1000
  @channels ~w(series x x0 x1 y y0 y1 angle r start end inner outer value median)
  @positions ~w(x x0 x1 y y0 y1)

  @doc """
  The tables of a realized Frame as HTML (§4): `{:ok, iodata}`. Options: `hidden:`
  (`true`, the stylesheet's `mw-frame-hidden` class), `caption:` (the summary's name),
  `limit:` (`1000`), `context:` (the render's `Macaw.Component.Context`, the value's by
  default, for the tables' ids). A value with no drawing has no table: `{:ok, []}`.
  """
  @spec html(term(), term()) :: {:ok, iodata()} | {:error, [{list(), term()}, ...]}
  def html(realized, opts \\ [])

  def html(%Value{} = value, opts) when is_list(opts) do
    with :ok <- check(opts) do
      limit = Keyword.get(opts, :limit, @limit)
      context = Keyword.get(opts, :context) || value.context

      caption =
        case Keyword.get(opts, :caption) do
          text when is_binary(text) -> text
          _none -> Summary.new(value).name
        end

      tables =
        value
        |> Layers.entries()
        |> Enum.filter(&(&1.data? or Diagram.items?(&1)))
        |> Enum.map(&table(&1, limit, value))
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq_by(&{&1.headers, &1.rows, &1.total})

      several? = length(tables) > 1
      hidden? = Keyword.get(opts, :hidden, true)

      {:ok,
       tables
       |> Enum.with_index(1)
       |> Enum.map(fn {table, n} -> write(table, caption, several?, hidden?, id(context, n)) end)}
    end
  end

  def html(%Value{}, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}
  def html(_realized, _opts), do: {:error, [{[:realized], {:type, Value}}]}

  defp check(opts) do
    faults =
      for {key, ok?} <- [
            limit: &(is_integer(&1) and &1 >= 0),
            hidden: &is_boolean/1,
            caption: &(is_binary(&1) or is_nil(&1)),
            context: &(is_struct(&1, Context) or is_nil(&1))
          ],
          Keyword.has_key?(opts, key),
          not ok?.(Keyword.get(opts, key)),
          do: {[key], :invalid}

    if faults == [], do: :ok, else: {:error, faults}
  end

  defp id(%Context{instance: instance} = context, n) when is_binary(instance),
    do: Context.id(context, "table-#{n}")

  defp id(_context, _n), do: nil

  # One data layer's table: its columns' headers, the rows it shows and how many it has.
  defp table(entry, limit, value) do
    case columns(entry) do
      [] ->
        nil

      columns ->
        total = Macaw.Data.Table.size(entry.table)
        shown = min(total, limit)
        formatters = Layers.formatters([entry], Layers.opts(value))

        cells =
          for column <- columns do
            format = cell_format(entry, column, formatters)

            entry.table
            |> Columns.read(column.field, window: {0, shown})
            |> Enum.map(fn
              nil -> ""
              v -> format.(v)
            end)
          end

        %{
          slot: entry.slot || entry.kind,
          headers: Enum.map(columns, &Layers.label(entry, &1.field)),
          rows: if(cells == [], do: [], else: Enum.zip_with(cells, & &1)),
          total: total
        }
    end
  end

  defp cell_format(entry, %{scale: scale} = column, formatters) when is_binary(scale) do
    if Layers.categorical?(entry, scale),
      do: cell_format(entry, %{column | scale: nil}, formatters),
      else: Map.get(formatters, {entry.frame, scale}, &Layers.plain/1)
  end

  defp cell_format(entry, %{field: f}, _formatters) do
    names = Layers.names(entry, f)
    &Layers.named(names, &1)
  end

  # The columns that say a layer's rows (§4), each `%{field, scale}`.
  defp columns(entry) do
    labeled = for f <- entry.labels, present?(entry, f), do: %{field: f, scale: nil}

    columns =
      cond do
        Diagram.items?(entry) ->
          for f <- Diagram.fields(entry), do: %{field: f, scale: nil}

        Layers.step?(entry, "stack") and entry.value != nil ->
          at =
            Enum.find_value(["x", "x0", "y0"], fn channel ->
              f = Layers.channel_field(entry, channel)
              if f, do: %{field: f, scale: Layers.scale_of(entry, channel)}
            end)

          series = if entry.series, do: %{field: entry.series, scale: nil}

          Enum.reject(
            [series, at, %{field: entry.value.field, scale: entry.value.scale}],
            &is_nil/1
          )

        Layers.step?(entry, "parallel") ->
          parallel_columns(entry)

        entry.value != nil and entry.value.channel == nil ->
          labeled ++ [%{field: entry.value.field, scale: nil}]

        true ->
          labeled ++ channel_columns(entry)
      end

    columns
    |> Enum.filter(&present?(entry, &1.field))
    |> Enum.uniq_by(& &1.field)
  end

  # Parallel coordinates (spec/04 §5.1): a polyline's `value` is the `parallel` step's
  # pixel, so its rows are said by their `id`, their `dimension` and the reading the step
  # placed, the second of its `fields` (`"value"` by default), each as it is.
  defp parallel_columns(entry) do
    step = Enum.find(entry.steps, &(Layers.op_of(&1) == "parallel"))

    reading =
      case Map.get(step, "fields") || Map.get(step, :fields) do
        [_dimension, f] when is_binary(f) -> f
        _default -> "value"
      end

    fields = [
      Layers.channel_field(entry, "id"),
      Layers.channel_field(entry, "dimension"),
      reading
    ]

    for f <- fields, f != nil, do: %{field: f, scale: nil}
  end

  defp channel_columns(entry) do
    projected? = entry.model.name == :geographic

    for channel <- @channels,
        f = Layers.channel_field(entry, channel),
        f != nil,
        scale <- [Layers.scale_of(entry, channel)],
        raw? <- [channel == "series" or (channel == "value" and entry.kind in ["arc", "rose"])],
        raw? or scale != nil or (projected? and channel in @positions),
        do: %{field: f, scale: if(raw?, do: nil, else: scale)}
  end

  defp present?(entry, f), do: Columns.type(entry.table, f) != nil

  defp write(table, caption, several?, hidden?, id) do
    caption = if several?, do: "#{caption}: #{table.slot}", else: caption
    shown = length(table.rows)

    caption =
      if table.total > shown,
        do: "#{caption} (the first #{shown} of #{table.total} rows)",
        else: caption

    class = if hidden?, do: "mw-frame-table mw-frame-hidden", else: "mw-frame-table"
    id = if id, do: [~s( id="), Summary.escape(id), ~s(")], else: []

    [
      ~s(<table class="),
      class,
      ~s("),
      id,
      "><caption>",
      Summary.escape(caption),
      "</caption><thead><tr>",
      Enum.map(table.headers, &[~s(<th scope="col">), Summary.escape(&1), "</th>"]),
      "</tr></thead><tbody>",
      Enum.map(table.rows, fn cells ->
        ["<tr>", Enum.map(cells, &["<td>", Summary.escape(&1), "</td>"]), "</tr>"]
      end),
      "</tbody></table>"
    ]
  end
end
