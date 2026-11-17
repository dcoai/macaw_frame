defmodule Macaw.Frame.Summary.Layers do
  @moduledoc false
  # What the summary, its data table and the keyboard's points read of a realized Frame
  # (spec/11 §2.2–§2.4, §4, §5.1): each drawn layer with its kind's contribution
  # (`Macaw.Frame.Layer.Summary`), the value it draws, where a row is, its series, and how
  # a value on each of its frame's scales is written. Copied from the reading half of
  # visualize's `Visualize.Chart.Summary` (`value/1`, `formatter/2`, `place/3`), over the
  # Frame's drawing rather than an applied chart.
  #
  # Every column is read through `Macaw.Frame.Columns` (through `Layer.Read.field/2`), and
  # nothing here reads a row through `Macaw.Data.Table.get/2`.

  alias Macaw.Data.{Schema, Unit}
  alias Macaw.Draw.{Quantity, Scale}
  alias Macaw.Frame.{Columns, Furniture, Value}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Label, Read}
  alias Macaw.Frame.Layer.Summary, as: Contribution
  alias Macaw.Layers.Names

  # The hierarchy layouts, whose `field` is the value each node is sized by.
  @hierarchies ["tree", "cluster", "pack", "partition", "treemap"]

  @typedoc "One drawn layer as the summary reads it."
  @type entry :: %{
          frame: String.t(),
          index: non_neg_integer(),
          slot: String.t() | nil,
          kind: String.t(),
          layer: map(),
          table: Macaw.Data.Table.t(),
          model: Model.t(),
          outer: Model.t(),
          node: map(),
          steps: [map()],
          contribution: Contribution.t(),
          data?: boolean(),
          value: map() | nil,
          where: [map()],
          series: String.t() | nil,
          schema: Schema.t() | nil,
          bindings: map(),
          labels: [String.t()],
          readings: non_neg_integer(),
          candidates: [non_neg_integer()]
        }

  @doc false
  # The realized frames in drawing order (`z`, ties by name), each `{name, model}`.
  @spec frames(Value.t()) :: [{String.t(), Model.t()}]
  def frames(%Value{drawing: %{models: models}, compiled: %{design: design}})
      when is_map(models) do
    nodes = Map.get(design, :frames) || %{}

    models
    |> Enum.sort_by(fn {name, _model} ->
      z = nodes |> Map.get(name, %{}) |> Map.get(:z, 0)
      {if(is_integer(z), do: z, else: 0), to_string(name)}
    end)
  end

  def frames(_value), do: []

  @doc false
  # Every drawn layer of a realized Frame, in drawing order of their frames, then by index.
  @spec entries(Value.t()) :: [entry()]
  def entries(%Value{drawing: %{entries: entries}}) when is_list(entries), do: entries

  def entries(%Value{drawing: %{layers: drawn}} = value) when is_list(drawn) do
    order = value |> frames() |> Enum.map(&elem(&1, 0)) |> Enum.with_index() |> Map.new()

    drawn = Enum.filter(drawn, &Map.has_key?(order, &1.frame))

    # A layer alone in its frame is told so, so a kind that is auxiliary beside a data
    # layer (a band) is the frame's data when nothing else is (spec/04 §4.4).
    alone = for {frame, [_one]} <- Enum.group_by(drawn, & &1.frame), into: MapSet.new(), do: frame

    drawn
    |> Enum.sort_by(&{Map.fetch!(order, &1.frame), &1.index})
    |> Enum.map(fn dl ->
      if MapSet.member?(alone, dl.frame),
        do:
          update_in(
            dl,
            [:layer],
            &Map.update(&1, "context", %{alone: true}, fn c -> Map.put(c, :alone, true) end)
          ),
        else: dl
    end)
    |> Enum.map(&entry(value, &1))
    |> Enum.reject(&is_nil/1)
  end

  def entries(_value), do: []

  defp entry(%Value{drawing: %{models: models}, compiled: compiled, context: context}, dl) do
    with %Model{} = outer <- Map.get(models, dl.frame),
         module when is_atom(module) and module != nil <- Map.get(dl.layer, "kind") do
      model = inner(outer)
      compiled_layer = Enum.find(compiled.layers, &(&1.index == dl.index)) || %{}
      contribution = contribution(module, dl.layer, dl.table, model)
      steps = Map.get(compiled_layer, :steps) || []
      bindings = if dl.slot, do: Map.get(context.bindings, dl.slot, %{}), else: %{}

      base = %{
        frame: dl.frame,
        index: dl.index,
        slot: dl.slot,
        kind: dl.kind,
        layer: dl.layer,
        table: dl.table,
        model: model,
        outer: outer,
        node: Map.get(compiled_layer, :node) || %{},
        steps: steps,
        contribution: contribution,
        data?: not contribution.auxiliary,
        # The source's schema, read by the fields the cell binds the roles to (`source/2`).
        schema: Map.get(context.schemas || %{}, dl.slot),
        bindings: bindings,
        labels: Label.fields(Map.get(dl.layer, "label"))
      }

      base = base |> Map.put(:value, value(base)) |> Map.put(:where, where(base))
      base |> Map.put(:series, series_field(base)) |> Map.merge(readings(base))
    else
      _none -> nil
    end
  end

  # A facet's layers are drawn in its panels' model.
  defp inner(%Model{panel_model: %Model{} = inner}), do: inner
  defp inner(model), do: model

  # A kind's contribution, or an auxiliary one for a kind that answers none.
  defp contribution(module, layer, table, model) do
    if function_exported?(module, :summary, 3) do
      case module.summary(layer, table, model) do
        %Contribution{} = contribution -> contribution
        _other -> %Contribution{auxiliary: true}
      end
    else
      %Contribution{auxiliary: true}
    end
  end

  # -- the value a layer draws (§2.3) -----------------------------------------------------

  @doc false
  # Whether a layer passes its rows through a step `op`.
  @spec step?(map(), String.t()) :: boolean()
  def step?(%{steps: steps}, op), do: Enum.any?(steps, &(op_of(&1) == op))

  @doc false
  # The op of a step node, by its string.
  @spec op_of(term()) :: String.t() | nil
  def op_of(%{} = step) do
    case Map.get(step, "op") || Map.get(step, :op) do
      op when is_binary(op) -> op
      op when is_atom(op) and op not in [nil, true, false] -> Atom.to_string(op)
      _none -> nil
    end
  end

  def op_of(_step), do: nil

  # What a layer's extremes and points are of: `field` (its column), `label` (its name),
  # `scale` (the scale it is written through, or `nil` for plain text) and `channel`. A
  # stacked layer's value is the row's own (`value`), a hierarchy's the field its layout
  # sizes by, any other's its kind's value channel when that reads a field.
  defp value(%{data?: false}), do: nil

  defp value(%{contribution: %{value: channel}} = entry) do
    cond do
      step?(entry, "stack") and Columns.type(entry.table, "value") != nil ->
        %{field: "value", label: "value", scale: scale_of(entry, "y"), channel: "y"}

      (layout = hierarchy(entry)) && is_binary(field_of(layout)) ->
        f = field_of(layout)
        %{field: f, label: label(entry, f), scale: nil, channel: nil}

      is_binary(channel) ->
        case channel_field(entry, channel) do
          nil ->
            nil

          f ->
            share? = channel == "value" and entry.kind in ["arc", "rose"]
            scale = if share?, do: nil, else: scale_of(entry, channel)
            %{field: f, label: label(entry, f), scale: scale, channel: channel}
        end

      # A path layer of cells colored by a field (a hexbin's count, a density's level): its
      # value is that field, read through no position (spec/11 §4).
      (f = path_color_field(entry)) && Columns.type(entry.table, f) != nil ->
        %{field: f, label: label(entry, f), scale: nil, channel: nil}

      true ->
        nil
    end
  end

  defp path_color_field(%{kind: "path"} = entry), do: color_field(entry)
  defp path_color_field(_entry), do: nil

  defp color_field(%{layer: layer}) do
    style = Map.get(layer, "style") || %{}

    Enum.find_value([:fill, :stroke], fn part ->
      case Map.get(style, part) do
        {:field, f} when is_binary(f) -> f
        _other -> nil
      end
    end)
  end

  defp hierarchy(entry), do: Enum.find(entry.steps, &(op_of(&1) in @hierarchies))

  defp field_of(step), do: Map.get(step, "field") || Map.get(step, :field)

  # How many rows of a layer read a number for its value, and the rows of least and
  # greatest reading: its contribution's per series where it is of the same channel, else
  # one pass over the value's column.
  defp readings(%{value: nil}), do: %{readings: 0, candidates: []}

  defp readings(%{value: %{channel: channel}, contribution: contribution})
       when channel != nil and channel == contribution.value do
    # The contribution's own: its placed rows read the value, and its extremes per series.
    count = if contribution.extremes == [], do: 0, else: contribution.count

    candidates =
      for %{least: l, greatest: g} <- contribution.extremes,
          i <- [l, g],
          is_integer(i),
          uniq: true,
          do: i

    %{readings: if(candidates == [], do: 0, else: count), candidates: candidates}
  end

  defp readings(%{value: %{field: f}} = entry) do
    {count, lo, hi} =
      entry
      |> column(f)
      |> Enum.reduce({0, 0, nil, nil}, fn
        v, {n, i, lo, hi} when is_number(v) ->
          lo = if lo == nil or v < elem(lo, 0), do: {v, i}, else: lo
          hi = if hi == nil or v > elem(hi, 0), do: {v, i}, else: hi
          {n + 1, i + 1, lo, hi}

        _none, {n, i, lo, hi} ->
          {n, i + 1, lo, hi}
      end)
      |> then(fn {n, _i, lo, hi} -> {n, lo, hi} end)

    %{readings: count, candidates: for({_v, i} <- [lo, hi], uniq: true, do: i)}
  end

  # Where a row is: its kind's where channels that read a field, each with its scale.
  defp where(%{contribution: %{where: where}} = entry) do
    for channel <- List.wrap(where),
        is_binary(channel),
        f = channel_field(entry, channel),
        f != nil,
        do: %{channel: channel, field: f, scale: scale_of(entry, channel)}
  end

  # The column a layer's series is read from: its series channel, else a stack's key.
  defp series_field(entry) do
    case channel_field(entry, "series") do
      nil -> if step?(entry, "stack") and has?(entry, "key"), do: "key"
      f -> f
    end
  end

  defp has?(entry, column), do: Columns.type(entry.table, column) != nil

  @doc false
  # The field a channel of a drawn layer reads, `nil` for a constant or none.
  @spec channel_field(map(), String.t()) :: String.t() | nil
  def channel_field(%{layer: layer}, channel) do
    case layer |> Map.get("channels", %{}) |> Map.get(channel) do
      {:field, f} when is_binary(f) -> f
      {:field, f} when is_atom(f) and f not in [nil, true, false] -> Atom.to_string(f)
      _constant -> nil
    end
  end

  @doc false
  # The scale a channel of a drawn layer reads through, when its frame realizes it.
  @spec scale_of(map(), String.t()) :: String.t() | nil
  def scale_of(%{layer: layer, model: model}, channel) do
    declared = layer |> Map.get("kind") |> scales(layer, model)

    case Map.get(declared, channel) do
      name when is_binary(name) -> if Map.has_key?(model.scales, name), do: name
      _pixels -> nil
    end
  end

  defp scales(module, layer, model) when is_atom(module) and module != nil do
    if function_exported?(module, :scales, 2) do
      case module.scales(layer, model) do
        %{} = scales -> scales
        _other -> %{}
      end
    else
      %{}
    end
  end

  defp scales(_module, _layer, _model), do: %{}

  # -- names and labels (§2.4, §8.3) ------------------------------------------------------

  @doc false
  # The source field a role of a slot is bound to, the role itself where none is.
  @spec source(map(), String.t()) :: String.t()
  def source(%{bindings: bindings}, role) do
    case Map.get(bindings || %{}, role) do
      field when is_binary(field) -> field
      _unbound -> role
    end
  end

  @doc false
  # Whether a scale of a drawn layer's frame is categorical (band, ordinal): its readings
  # are categories, written by their declared names.
  @spec categorical?(map(), String.t()) :: boolean()
  def categorical?(%{model: model}, scale) do
    case Map.get(model.scales, scale) do
      %struct{} -> struct in [Macaw.Draw.Scale.Band, Macaw.Draw.Scale.Ordinal]
      _none -> false
    end
  end

  @doc false
  # The words that head a field: its schema's label, else its name with `_` as spaces.
  @spec label(map(), String.t()) :: String.t()
  def label(%{schema: %Schema{} = schema} = entry, field) do
    case Schema.fetch(schema, source(entry, field), :label) do
      {:ok, label} when is_binary(label) and label != "" -> label
      _none -> humanize(field)
    end
  end

  def label(_entry, field), do: humanize(field)

  @doc false
  # Whether the field's schema gives it a label of its own.
  @spec labeled?(map(), String.t()) :: boolean()
  def labeled?(%{schema: %Schema{} = schema} = entry, field),
    do:
      match?(
        {:ok, l} when is_binary(l) and l != "",
        Schema.fetch(schema, source(entry, field), :label)
      )

  def labeled?(_entry, _field), do: false

  @doc false
  # A field's declared value names, `%{}` where its schema declares none.
  @spec names(map(), String.t() | nil) :: map()
  def names(%{schema: %Schema{} = schema} = entry, field) when is_binary(field) do
    case Schema.value_names(schema, source(entry, field)) do
      %{} = names -> names
      _none -> %{}
    end
  end

  def names(_entry, _field), do: %{}

  @doc false
  # A category value by its declared name, else as plain text (§2.4).
  @spec named(map(), term()) :: String.t()
  def named(names, value) when map_size(names) == 0, do: plain(value)

  def named(names, value) do
    case Names.fetch(names, value) do
      {:ok, name} when is_binary(name) -> name
      _none -> plain(value)
    end
  end

  # -- writing values (§2.4) --------------------------------------------------------------

  @doc false
  # How a value on `scale` of `model` is written (§2.4): a time scale's by its axis's tick
  # format, in the context's zone; a number on a scale with an axis by the axis's explicit
  # `format`, else in its measure's display unit with its symbol, else to four significant
  # digits, inside the axis's `prefix` and `unit`; anything else, and a value on a scale
  # with no axis, as plain text. `opts` are the furniture's (`schemas:`, `bindings:`).
  @spec formatter(Model.t(), String.t() | nil, keyword()) :: (term() -> String.t())
  def formatter(model, scale, opts \\ [])

  def formatter(%Model{} = model, scale, opts) when is_binary(scale) do
    node = axis_node(model, scale, opts)
    realized = Map.get(model.scales, scale)

    case {node, realized} do
      {nil, _scale} -> &plain/1
      {_node, nil} -> &plain/1
      {node, %Scale.Time{}} -> time_format(model, node, opts)
      {node, realized} -> node |> number_format(realized, model.system) |> wrapped(node)
    end
  end

  def formatter(_model, _scale, _opts), do: &plain/1

  @doc false
  # The axis node of `model` drawing `scale`, with its measure as the furniture reads it.
  @spec axis_node(Model.t(), String.t(), keyword()) :: map() | nil
  def axis_node(%Model{} = model, scale, opts) do
    case Enum.find(Furniture.axis_nodes(model), &(Names.name(Map.get(&1, :scale)) == scale)) do
      nil -> nil
      node -> Furniture.measured(model, node, opts)
    end
  end

  defp time_format(model, node, opts) do
    case Furniture.axis(model, node, opts) do
      {:ok, axis} -> fn value -> Furniture.written(axis.tick_format, value) end
      {:error, _faults} -> &plain/1
    end
  end

  defp number_format(%{format: :duration}, _scale, _system),
    do: numbers(&(Macaw.Draw.Format.plain(&1) <> "s"))

  defp number_format(%{format: spec}, _scale, _system) when is_binary(spec) do
    case Macaw.Data.Format.parse(spec) do
      {:ok, format} -> numbers(&Macaw.Data.Format.number(format, &1))
      _refused -> &plain/1
    end
  end

  defp number_format(%{measure: %{} = measure}, %{domain: domain}, system)
       when is_list(domain) do
    unit = Map.get(measure, :unit)

    display =
      case Quantity.display_unit(domain, measure, system: system) do
        {:ok, display} when is_binary(display) -> display
        _none -> unit
      end

    suffix =
      case Quantity.suffix(display) do
        text when is_binary(text) -> text
        _unread -> ""
      end

    numbers(fn value ->
      scaled =
        with true <- is_binary(unit) and is_binary(display) and unit != display,
             {:ok, converted} <- Unit.convert(value, unit, display) do
          converted
        else
          _same -> value
        end

      plain(scaled) <> suffix
    end)
  end

  defp number_format(_node, _scale, _system), do: &plain/1

  defp numbers(format) do
    fn
      value when is_number(value) -> format.(value)
      value -> plain(value)
    end
  end

  defp wrapped(format, node) do
    case {Map.get(node, :prefix), Map.get(node, :unit)} do
      {nil, nil} ->
        format

      {prefix, unit} ->
        fn value -> text(prefix) <> format.(value) <> text(unit) end
    end
  end

  defp text(nil), do: ""
  defp text(value) when is_binary(value), do: value
  defp text(value), do: plain(value)

  @significant (case Macaw.Data.Format.parse(",.4~r") do
                  {:ok, format} -> format
                end)

  @doc false
  # A value as plain text (§2.4): a number to four significant digits, a time as its ISO
  # 8601 spelling, a string as itself, anything else as its plain text.
  @spec plain(term()) :: String.t()
  def plain(value) when is_number(value) do
    if value == value and abs(value) < 1.0e300,
      do: Macaw.Data.Format.number(@significant, value),
      else: Macaw.Draw.Format.plain(value)
  end

  def plain(value) when is_binary(value), do: value
  def plain(nil), do: ""
  def plain(value) when is_atom(value), do: Atom.to_string(value)
  def plain(%DateTime{} = value), do: DateTime.to_iso8601(value)
  def plain(%Date{} = value), do: Date.to_iso8601(value)
  def plain(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
  def plain(%Macaw.Draw.IR.Path{}), do: "shape"
  def plain(value), do: Macaw.Draw.Format.plain(value)

  @doc false
  # A field's name as words: `_` as a space.
  @spec humanize(term()) :: String.t()
  def humanize(name), do: name |> to_string() |> String.replace("_", " ")

  @doc false
  # A drawn layer's column by field, its raw readings in index order.
  @spec column(map(), String.t() | nil) :: list()
  def column(%{table: table}, nil), do: List.duplicate(nil, Macaw.Data.Table.size(table))
  def column(%{table: table}, field), do: Read.field(table, field)

  @doc false
  # The formatter of each scale a drawn layer's value and where read, by scale name.
  @spec formatters([map()], keyword()) :: %{{String.t(), String.t() | nil} => function()}
  def formatters(entries, opts) do
    for entry <- entries,
        scale <- [entry.value && entry.value.scale | Enum.map(entry.where, & &1.scale)],
        uniq: true,
        into: %{} do
      {{entry.frame, scale}, formatter(entry.model, scale, opts)}
    end
  end

  @doc false
  # The furniture's options a realized value reads its measures with.
  @spec opts(Value.t()) :: keyword()
  def opts(%Value{context: context}) when is_map(context),
    do: [schemas: context.schemas, bindings: context.bindings]

  def opts(_value), do: []
end
