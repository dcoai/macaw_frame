defmodule Macaw.Frame.Summary do
  @moduledoc """
  The text summary of a realized Frame (spec/11 §2, §3, §10): what a screen reader says
  for it, **generated rather than written**, so every Frame has one and it follows the
  data. Copied from visualize's `Visualize.Chart.Summary`, reading the Frame's drawing
  and its layers' contributions (`Macaw.Frame.Layer.Summary`, spec/04 §1.11) in place of
  an applied chart and a list of mark types.

  `new/1` reads a realized Frame (its `Macaw.Frame.Value` over its latest deliveries) into
  `%Macaw.Frame.Summary{name, frames}`, each of the design's frames in drawing order (`z`,
  ties by name) as `%{name, kind, series, rows, noun, axes, extremes, panels, network, walk}`:

  - **The name** is the design's `meta.name`, else the first frame's kind with its first
    letter capitalized (`"Line chart"`).
  - **The kind** is the first rule that holds (§2.2): a `"geographic"` model is a `"map"`;
    a data layer whose kind contributes `"gauge"` makes a gauge; a layout step's phrase
    (each spatial step declares its own, `phrase/0`; a partition under an arc is a
    `"sunburst"`; a `bin` operation names a `"histogram"`, a `spectrum` a `"spectrum"`);
    the first data layer's phrase, which in a polar model is its polar phrase; otherwise
    `"chart"`. Nothing here lists layer kinds: a registered kind summarizes itself.
  - **The series, rows, axes, extremes and panels** are §2.3's, every value written as its
    axis writes it (§2.4), a category value by its declared name.
  - **A network** (a tree's, a cluster's, a sankey's or a force layout's, spec/13 §5) says
    its nodes and links as its layers' layout steps answer them, a tree's depth and a flow
    diagram's total value, in a sentence after the kind's.
  - **A diagram** (spec/13 §7.3) is walked after its kind (`walk`): a layered graph by its
    entry nodes and the paths from them, a sequence diagram by its messages in order, a
    Gantt chart by its sections and tasks with their dates, a timeline by its periods and
    events. A layered step's `diagram` option names a state, class or ER diagram, and a
    Gantt step of milestones alone a timeline.

  `text/1` writes it as sentences (§2.5). `table/2` is the data-table fallback
  (`Macaw.Frame.Summary.Table`, §4), and `attrs/2` and `description/2` name the element
  that stands for the Frame (§3). The value's drawing holds its summary, made once per
  realization (`Macaw.Frame.Value`), so a render reads it and a hover or a move never
  re-derives it.

  Every column is read through `Macaw.Frame.Columns`; no row is read through
  `Macaw.Data.Table.get/2`.
  """

  alias Macaw.Frame.{Columns, Value}
  alias Macaw.Frame.Coordinates.{Facet, Model}
  alias Macaw.Frame.Summary.Layers
  alias Macaw.Layers.Names

  defstruct name: "Chart", frames: []

  @typedoc "An axis as the summary says it: its scale's range, or its categories."
  @type axis :: %{
          scale: String.t(),
          side: atom(),
          title: String.t(),
          range: {String.t(), String.t()} | nil,
          categories: [String.t()] | nil
        }

  @typedoc """
  The highest and the lowest value one value name draws, each with where it is; `rows` is
  how many readings there were, and a value of one row says that row alone.
  """
  @type extreme :: %{
          field: String.t(),
          rows: non_neg_integer(),
          high: {String.t(), String.t() | nil},
          low: {String.t(), String.t() | nil}
        }

  @typedoc "One frame of the summary."
  @type frame :: %{
          name: String.t(),
          kind: String.t(),
          series: [String.t()],
          rows: non_neg_integer(),
          noun: String.t(),
          axes: [axis()],
          extremes: [extreme()],
          panels: %{count: non_neg_integer(), by: String.t() | nil} | nil,
          network: map() | nil,
          walk: String.t() | nil
        }

  @type t :: %__MODULE__{name: String.t(), frames: [frame()]}

  # The categories, series and values a sentence lists before it says how many more.
  @listed 10

  # A data operation's phrase (§2.2): a spatial step's is the step's own `phrase/0`.
  @operations %{"bin" => "histogram", "spectrum" => "spectrum"}

  @doc """
  The summary of a realized Frame (§2.1): its name and, per frame in drawing order, its
  kind, series, rows, axes, extremes and panels. A value with no drawing is a summary of
  no frame, named `"Chart"` or by its design's `meta.name`.
  """
  @spec new(term()) :: t()
  def new(%Value{drawing: %{summary: %__MODULE__{} = summary}}), do: summary
  def new(%Value{} = value), do: derive(value)
  def new(_other), do: %__MODULE__{}

  @doc false
  # The summary derived from a realized value, as the realization holds it.
  @spec derive(Value.t()) :: t()
  def derive(%Value{} = value) do
    entries = Layers.entries(value)
    opts = Layers.opts(value)
    formatters = Layers.formatters(entries, opts)

    frames =
      for {name, model} <- Layers.frames(value) do
        mine = Enum.filter(entries, &(&1.frame == name))
        frame(name, model, mine, value, formatters, opts)
      end

    %__MODULE__{name: name(value, frames), frames: frames}
  end

  @doc """
  The summary as sentences (§2.5): per frame, the kind with its series, one sentence per
  axis, then the extremes; a design of several frames says each frame's name first. A
  realized Frame is summarized first.
  """
  @spec text(term()) :: String.t()
  def text(%__MODULE__{frames: frames}) do
    many? = length(frames) > 1
    frames |> Enum.map(&frame_text(&1, many?)) |> Enum.join(" ")
  end

  def text(%Value{} = value), do: value |> new() |> text()
  def text(_other), do: ""

  @doc """
  The data-table fallback (§4): `{:ok, html}`, one `<table>` per data layer, beside the
  root and visually hidden. Options: `hidden:` (`true`), `caption:`, `limit:` (`1000`),
  `context:` (the render's, for the tables' ids and the schemas' labels).
  """
  @spec table(term(), term()) :: {:ok, iodata()} | {:error, [{list(), term()}, ...]}
  def table(realized, opts \\ []), do: Macaw.Frame.Summary.Table.html(realized, opts)

  @doc """
  The attributes that make an element stand for the Frame (§3): `role="img"`, the name as
  `aria-label` and `aria-describedby` the id of `description/2`'s element. A keyword list.
  A summary with no name is labeled `"Chart"`.
  """
  @spec attrs(term(), term()) :: keyword()
  def attrs(%__MODULE__{name: name}, id) when is_binary(id),
    do: [role: "img", "aria-label": name, "aria-describedby": id]

  def attrs(%Value{} = value, id), do: attrs(new(value), id)
  def attrs(_summary, id) when is_binary(id), do: attrs(%__MODULE__{}, id)
  def attrs(_summary, _id), do: attrs(%__MODULE__{}, "desc")

  @doc """
  The element `attrs/2` points at (§3): the summary's sentences in a visually hidden
  paragraph with the id `id`, the Frame's stylesheet's `mw-frame-hidden` class, never a
  `style` attribute. Its text is escaped.
  """
  @spec description(term(), term()) :: String.t()
  def description(summary, id) when is_binary(id) do
    IO.iodata_to_binary([
      ~s(<p class="mw-frame-hidden" id="),
      escape(id),
      ~s(">),
      escape(text(summary)),
      "</p>"
    ])
  end

  def description(summary, _id), do: description(summary, "desc")

  @doc false
  # Text escaped for HTML content and attribute values alike.
  @spec escape(term()) :: iodata()
  def escape(text) do
    {:safe, iodata} = Phoenix.HTML.html_escape(to_string(text))
    iodata
  end

  # -- the name (§2.1) ------------------------------------------------------------------------

  defp name(%Value{compiled: %{design: design}}, frames) do
    case design |> Map.get(:meta, %{}) |> then(&if(is_map(&1), do: Map.get(&1, :name))) do
      name when is_binary(name) and name != "" -> name
      _none -> frames |> List.first(%{kind: "chart"}) |> Map.fetch!(:kind) |> capitalize()
    end
  end

  defp name(_value, frames),
    do: frames |> List.first(%{kind: "chart"}) |> Map.fetch!(:kind) |> capitalize()

  # -- one frame -------------------------------------------------------------------------------

  defp frame(name, model, entries, value, formatters, opts) do
    data = Enum.filter(entries, & &1.data?)
    valued = Enum.filter(data, &valued?/1)
    counted = List.first(valued) || Enum.max_by(data, & &1.contribution.count, fn -> nil end)
    kind = kind(model, data, value)

    frame = %{
      name: name,
      kind: kind,
      series: series(data),
      rows: if(counted, do: counted.contribution.count, else: 0),
      noun: noun(model, counted, kind),
      axes: axes(model, entries, valued, value, opts),
      extremes: extremes(valued, formatters),
      panels: panels(model),
      network: network(entries),
      walk: nil
    }

    # A diagram's rows are its nodes, messages, tasks or events, and its positions are the
    # layout's, no reading: it is walked (spec/13 §7.3) and has no extremes, its series
    # only those a series channel reads.
    case Macaw.Frame.Summary.Diagram.walk(entries) do
      nil ->
        frame

      walk ->
        %{
          frame
          | rows: walk.rows,
            noun: walk.noun,
            series: series(Enum.filter(data, &(&1.series != nil))),
            extremes: [],
            walk: walk.text
        }
    end
  end

  # A network's or a tree's counts (spec/13 §5): its nodes and links as its layers' layout
  # steps answer them (a layer per output, the node layers' rows summed), a tree's depth
  # and a flow diagram's total value; `nil` for a frame laying out none.
  @networks %{"tree" => :tree, "cluster" => :tree, "sankey" => :flows, "force" => :graph}

  defp network(entries) do
    laid =
      for entry <- entries,
          step = Enum.find(entry.steps, &Map.has_key?(@networks, &1["op"])),
          step != nil,
          do:
            {Map.fetch!(@networks, step["op"]), to_string(step["output"] || "nodes"), entry.table}

    case laid do
      [] ->
        nil

      [{form, _, _} | _] ->
        nodes = for {_, "nodes", table} <- laid, do: table
        links = for {_, "links", table} <- laid, do: table
        size = &Enum.sum(Enum.map(&1, fn t -> Macaw.Data.Table.size(t) end))

        depth =
          nodes
          |> Enum.flat_map(&Columns.read(&1, "depth"))
          |> Enum.filter(&is_number/1)
          |> Enum.max(fn -> 0 end)

        total =
          links
          |> Enum.flat_map(&Columns.read(&1, "value"))
          |> Enum.filter(&is_number/1)
          |> Enum.sum()

        %{form: form, nodes: size.(nodes), links: size.(links), depth: depth, total: total}
    end
  end

  defp valued?(%{readings: n}), do: n > 0

  defp panels(%Model{module: Facet, panels: panels, node: node}) do
    by = node |> Map.get(:facet, %{}) |> then(&if(is_map(&1), do: Map.get(&1, :by)))
    %{count: length(panels), by: if(by, do: Layers.humanize(Names.name(by)))}
  end

  defp panels(_model), do: nil

  # -- the kind (§2.2) ----------------------------------------------------------------------

  defp kind(%Model{name: :geographic}, _data, _value), do: "map"

  defp kind(_model, data, value) do
    cond do
      Enum.any?(data, &(&1.contribution.kind == "gauge")) -> "gauge"
      phrase = Enum.find_value(data, &layout_phrase(&1, data, value)) -> phrase
      first = Enum.find_value(data, & &1.contribution.kind) -> first
      true -> "chart"
    end
  end

  defp layout_phrase(entry, data, value) do
    Enum.find_value(entry.steps, fn step ->
      op = Layers.op_of(step)

      cond do
        op == nil -> nil
        op == "partition" and Enum.any?(data, &(&1.kind == "arc")) -> "sunburst"
        Map.has_key?(@operations, op) -> Map.fetch!(@operations, op)
        true -> step_phrase(value, op, step)
      end
    end)
  end

  # A step's phrase: by its node where the step names its diagram by an option
  # (`phrase/1`, spec/13 §7.3), else its own.
  defp step_phrase(%Value{registry: %{operations: operations}}, op, step) do
    with {:ok, module} <- Macaw.Data.Operations.Registry.transform(operations, op),
         phrase when is_binary(phrase) <- module_phrase(module, step) do
      phrase
    else
      _none -> nil
    end
  end

  defp step_phrase(_value, _op, _step), do: nil

  defp module_phrase(module, step) do
    cond do
      function_exported?(module, :phrase, 1) -> module.phrase(step)
      function_exported?(module, :phrase, 0) -> module.phrase()
      true -> nil
    end
  end

  # What a frame's rows are called, by its first data layer's word.
  defp noun(%Model{name: :geographic}, _counted, _kind), do: "shapes"
  defp noun(_model, nil, _kind), do: "items"

  defp noun(_model, %{kind: kind_name}, kind) do
    cond do
      kind_name == "path" -> "shapes"
      kind == "gauge" -> "readings"
      kind =~ "bar chart" -> "bars"
      kind in ["heatmap", "rectangle chart", "treemap", "icicle"] -> "cells"
      kind in ["pie chart", "donut chart", "sunburst"] -> "slices"
      true -> "points"
    end
  end

  # -- series (§2.3) ------------------------------------------------------------------------

  # The series in order of first appearance: every data layer's series readings by their
  # declared names (a stacked layer's keys), else the value's name of a layer that draws
  # a number; one name is said once.
  defp series(data) do
    data
    |> Enum.flat_map(fn entry ->
      cond do
        entry.series != nil ->
          names = Layers.names(entry, entry.series)

          entry
          |> Layers.column(entry.series)
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()
          |> Enum.map(&Layers.named(names, &1))

        valued?(entry) ->
          [entry.value.label]

        true ->
          []
      end
    end)
    |> Enum.uniq()
  end

  # -- axes (§2.3) --------------------------------------------------------------------------

  defp axes(model, entries, valued, value, opts) do
    labels = value |> labels() |> Enum.filter(&(Map.get(&1, :frame) in [nil, model.frame]))

    for node <- Macaw.Frame.Furniture.axis_nodes(model),
        name = Names.name(Map.get(node, :scale)),
        is_binary(name),
        scale = Map.get(model.scales, name),
        scale != nil,
        axis = axis(model, node, name, scale, entries, valued, labels, opts),
        axis != nil,
        do: axis
  end

  defp labels(%Value{compiled: %{design: design}}),
    do: Macaw.Frame.Labels.shown(Map.get(design, :labels))

  defp labels(_value), do: []

  defp axis(model, node, name, scale, entries, valued, labels, opts) do
    said = %{
      scale: name,
      side: side(model, node, name),
      title: title(model, node, name, entries, valued, labels, opts),
      range: nil,
      categories: nil
    }

    case Map.get(scale, :domain) do
      [_ | _] = domain ->
        if categorical?(scale) or not Enum.all?(domain, &orderable?/1) do
          names = axis_names(entries, name)
          %{said | categories: Enum.map(domain, &Layers.named(names, &1))}
        else
          {lo, hi} = Enum.min_max_by(domain, &order/1)
          format = Layers.formatter(model, name, opts)
          %{said | range: {format.(lo), format.(hi)}}
        end

      _empty ->
        nil
    end
  end

  defp side(_model, node, _name) do
    case Map.get(node, :side) do
      side when side in [:top, :bottom, :left, :right] -> side
      side when is_binary(side) -> side_atom(side)
      _none -> :bottom
    end
  end

  defp side_atom("top"), do: :top
  defp side_atom("left"), do: :left
  defp side_atom("right"), do: :right
  defp side_atom(_bottom), do: :bottom

  defp categorical?(%struct{}),
    do: struct in [Macaw.Draw.Scale.Band, Macaw.Draw.Scale.Ordinal]

  defp categorical?(_scale), do: false

  # The declared names of the field a layer binds to a categorical scale.
  defp axis_names(entries, scale) do
    Enum.find_value(entries, %{}, fn entry ->
      Enum.find_value(entry.layer |> Map.get("channels", %{}) |> Map.keys(), fn channel ->
        with ^scale <- Layers.scale_of(entry, channel),
             f when is_binary(f) <- Layers.channel_field(entry, channel),
             names when map_size(names) > 0 <- Layers.names(entry, f) do
          names
        else
          _none -> nil
        end
      end)
    end)
  end

  # An axis's title (§2.3): the label anchored at the axis, else the measure's label (the
  # bound field's schema label, else the axis's measure), else the fields the layers bind
  # to the scale (the layers that draw a value when one of them does), else its name.
  defp title(model, node, name, entries, valued, labels, opts) do
    anchored =
      Enum.find_value(labels, fn label ->
        with {:axis, scale} <- Map.get(label, :anchor),
             true <- Names.same?(scale, name),
             text when is_binary(text) and text != "" <- Map.get(label, :text) do
          text
        else
          _none -> nil
        end
      end)

    anchored || schema_label(entries, name) || measure_label(model, node, opts) ||
      bound(valued, name) || bound(Enum.filter(entries, & &1.data?), name) || name
  end

  defp schema_label(entries, scale) do
    Enum.find_value(entries, fn entry ->
      Enum.find_value(bound_fields(entry, scale), fn f ->
        if Layers.labeled?(entry, f), do: Layers.label(entry, f)
      end)
    end)
  end

  defp measure_label(model, node, opts) do
    with %{measure: %{} = measure} <- Macaw.Frame.Furniture.measured(model, node, opts),
         true <-
           Map.has_key?(Map.get(node, :measure) || %{}, :unit) or
             Map.has_key?(Map.get(node, :measure) || %{}, :quantity),
         {:ok, label} when is_binary(label) <- Macaw.Data.Quantity.label(measure) do
      label
    else
      _none -> nil
    end
  end

  defp bound(entries, scale) do
    titles =
      for entry <- entries,
          f <- Enum.take(bound_fields(entry, scale), 1),
          uniq: true,
          do:
            if(Layers.step?(entry, "stack") and f in ["y0", "y1"],
              do: "value",
              else: Layers.humanize(f)
            )

    if titles != [], do: words(titles)
  end

  @titling ~w(x y angle r x0 y0 x1 y1 value median)

  defp bound_fields(entry, scale) do
    for channel <- @titling,
        Layers.scale_of(entry, channel) == scale,
        f = Layers.channel_field(entry, channel),
        f != nil,
        do: f
  end

  defp orderable?(value),
    do:
      is_number(value) or is_struct(value, DateTime) or is_struct(value, NaiveDateTime) or
        is_struct(value, Date)

  defp order(%DateTime{} = value), do: DateTime.to_unix(value, :microsecond)

  defp order(%NaiveDateTime{} = value),
    do: NaiveDateTime.diff(value, ~N[1970-01-01 00:00:00], :microsecond)

  defp order(%Date{} = value), do: Date.to_gregorian_days(value)
  defp order(value), do: value

  # -- extremes (§2.3) ----------------------------------------------------------------------

  # One highest and one lowest per value: the layers that draw one value name through one
  # scale are one value. Each layer's contribution names its rows of least and greatest
  # reading per series; the value's are the least and greatest of those.
  defp extremes(valued, formatters) do
    valued
    |> Enum.group_by(&{&1.value.label, &1.value.scale})
    |> Enum.sort_by(fn {_key, [first | _]} -> Enum.find_index(valued, &(&1 == first)) end)
    |> Enum.map(fn {_key, group} -> extreme(group, formatters) end)
    |> Enum.reject(&is_nil/1)
  end

  defp extreme([%{value: value} = first | _] = group, formatters) do
    candidates = for entry <- group, i <- entry.candidates, do: {entry, i}

    readings =
      for {entry, i} <- candidates,
          [v] <- [Columns.read(entry.table, entry.value.field, window: {i, 1})],
          is_number(v),
          do: {v, entry, i}

    rows = Enum.reduce(group, 0, &(&2 + &1.readings))

    case readings do
      [] ->
        nil

      readings ->
        format = Map.get(formatters, {first.frame, value.scale}, &Layers.plain/1)
        {hi, hi_entry, hi_i} = Enum.max_by(readings, &elem(&1, 0))
        {lo, lo_entry, lo_i} = Enum.min_by(readings, &elem(&1, 0))

        %{
          field: value.label,
          rows: rows,
          high: {format.(hi), at(hi_entry, hi_i, formatters)},
          low: {format.(lo), at(lo_entry, lo_i, formatters)}
        }
    end
  end

  @doc false
  # Where row `i` of a drawn layer is (§2.3): its where channels as the frame writes them,
  # then its series; else its name: its series, else the first field its inline label
  # reads.
  @spec at(map(), non_neg_integer(), map()) :: String.t() | nil
  def at(entry, i, formatters) do
    case place(entry, i, formatters) do
      nil ->
        named_at(entry, i)

      place ->
        case series_at(entry, i) do
          nil -> place
          series -> "#{place} in #{series}"
        end
    end
  end

  @doc false
  # Where row `i` is along its where channels, without its series; `nil` with none.
  @spec place(map(), non_neg_integer(), map()) :: String.t() | nil
  def place(entry, i, formatters) do
    places =
      for %{field: f, scale: scale} <- entry.where,
          [reading] <- [Columns.read(entry.table, f, window: {i, 1})],
          reading != nil do
        written =
          if scale && not Layers.categorical?(entry, scale),
            do: Map.get(formatters, {entry.frame, scale}, &Layers.plain/1).(reading),
            else: Layers.named(Layers.names(entry, f), reading)

        "#{Layers.label(entry, f)} #{written}"
      end

    if places != [], do: Enum.join(places, ", ")
  end

  defp series_at(%{series: nil}, _i), do: nil

  defp series_at(%{series: f} = entry, i) do
    case Columns.read(entry.table, f, window: {i, 1}) do
      [nil] -> nil
      [value] -> Layers.named(Layers.names(entry, f), value)
      _none -> nil
    end
  end

  defp named_at(entry, i) do
    series_at(entry, i) ||
      Enum.find_value(entry.labels, fn f ->
        case Columns.read(entry.table, f, window: {i, 1}) do
          [value] when value != nil -> Layers.named(Layers.names(entry, f), value)
          _none -> nil
        end
      end)
  end

  # -- sentences (§2.5) ---------------------------------------------------------------------

  defp frame_text(frame, many?) do
    lead = if many?, do: "#{capitalize(Layers.humanize(frame.name))}: ", else: ""

    sentences =
      [series_sentence(frame)] ++
        Enum.map(frame.axes, &axis_sentence/1) ++ Enum.map(frame.extremes, &extreme_sentence/1)

    lead <> Enum.join(sentences, " ")
  end

  defp series_sentence(%{kind: kind, series: series, rows: rows, noun: noun} = frame) do
    kind = capitalize(kind)

    said =
      case series do
        [] -> "#{kind}, #{counted(rows, noun)}"
        [one] -> "#{kind}, 1 series (#{one}) of #{counted(rows, noun)}"
        many -> "#{kind}, #{length(many)} series: #{listed(many)}"
      end

    said =
      case frame.panels do
        %{count: n, by: by} when is_binary(by) -> "#{said}, in #{n} panels by #{by}."
        %{count: n} -> "#{said}, in #{n} panels."
        nil -> said <> "."
      end

    said =
      case Map.get(frame, :network) do
        nil -> said
        network -> said <> " " <> network_sentence(network)
      end

    case Map.get(frame, :walk) do
      nil -> said
      walk -> said <> " " <> walk
    end
  end

  defp network_sentence(%{form: :tree} = n),
    do: "#{counted(n.nodes, "nodes")}, #{counted(n.links, "links")}, depth #{trunc(n.depth)}."

  defp network_sentence(%{form: :flows} = n),
    do: "#{counted(n.nodes, "nodes")}, #{counted(n.links, "flows")}, total #{number(n.total)}."

  defp network_sentence(n), do: "#{counted(n.nodes, "nodes")}, #{counted(n.links, "links")}."

  defp number(n) when is_float(n) and n == trunc(n), do: Integer.to_string(trunc(n))
  defp number(n), do: to_string(n)

  defp counted(1, noun), do: "1 " <> String.trim_trailing(noun, "s")
  defp counted(n, noun), do: "#{n} #{noun}"

  defp listed(list) when length(list) > @listed,
    do: Enum.join(Enum.take(list, @listed), ", ") <> " and #{length(list) - @listed} more"

  defp listed(list), do: words(list)

  defp axis_sentence(%{side: side, scale: scale, title: title} = axis) do
    lead = "#{axis_name(side, scale)} #{title}"

    case axis do
      %{range: {lo, hi}} ->
        "#{lead}, from #{lo} to #{hi}."

      %{categories: [one]} ->
        "#{lead}, 1 category: #{one}."

      %{categories: categories} when length(categories) > @listed ->
        "#{lead}, #{length(categories)} categories from #{hd(categories)} to #{List.last(categories)}."

      %{categories: categories} ->
        "#{lead}, #{length(categories)} categories: #{words(categories)}."
    end
  end

  defp axis_name(_side, "angle"), do: "Angle axis"
  defp axis_name(_side, "r"), do: "Radius axis"
  defp axis_name(side, _scale), do: capitalize(Atom.to_string(side)) <> " axis"

  defp extreme_sentence(%{field: field, rows: 1, high: {value, at}}),
    do: "#{capitalize(field)} #{value}#{at(at)}."

  defp extreme_sentence(%{field: field, high: {hi, hi_at}, low: {lo, lo_at}}),
    do: "Highest #{field} #{hi}#{at(hi_at)}; lowest #{field} #{lo}#{at(lo_at)}."

  defp at(nil), do: ""
  defp at(where), do: " at " <> where

  defp words([one]), do: one
  defp words(list), do: Enum.join(Enum.drop(list, -1), ", ") <> " and " <> List.last(list)

  defp capitalize(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
  defp capitalize(""), do: ""
end
