defmodule Macaw.Frame.Layers.Choose do
  @moduledoc """
  The `choose` kind (spec/04 §4.15), copied from visualize's `Visualize.Chart.Mark`
  `:choose`: each row drawn by the case its value names.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `series` | series | category, text, number | |

  Keys of its own: `on` (a field, required), `cases` (a map from a value's spelling to a
  **choice**) and `else` (a choice). A choice is a node of `kind` (`circle`, `symbol`,
  `text` or `rect`), `channels`, `options`, `style` and `label`: its channels are the choose
  layer's with its own over them. A value names a case by its spelling, never made into an
  atom; a value no case names draws `else`, and with no `else` nothing. The rows are split
  by case, each case's rows drawn by its child kind over exactly those rows, the cases in
  the order of their names, then `else`, in one group `class="mw-layer mw-layer-choose"`.
  **Coverage** (`coverage/3`): an `on` field whose schema declares `values` needs a case for
  each, or an `else`; a missing one is `{:uncovered, values}` at `cases`. Legend: the
  declared values, each swatched by its case's style. Budget: `w`. Summary word: the first
  case kind's.
  """

  use Macaw.Frame.Layer

  import Macaw.Frame.Document.Schema.Spec, only: [spec: 3, spec: 4]

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.{Hit, Layer}
  alias Macaw.Frame.Layer.{Channel, Read, Summary}
  alias Macaw.Layers.Names

  @children %{
    "circle" => Macaw.Frame.Layers.Circle,
    "symbol" => Macaw.Frame.Layers.Symbol,
    "text" => Macaw.Frame.Layers.Text,
    "rect" => Macaw.Frame.Layers.Rect
  }

  @impl true
  def name, do: :choose

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: []

  @doc "The kind's own keys of the layer node: `on`, `cases` and `else` (spec/02 §5.3)."
  @spec keys() :: [map()]
  def keys,
    do: [
      spec(:on, :term, :binding, required: true),
      spec(:cases, :term, :content, default: %{}),
      spec(:else, :term, :content)
    ]

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def legend(layer, _scale) do
    case on(layer) do
      nil -> %{fields: [], swatch: :fill}
      field -> %{fields: [field], swatch: :fill}
    end
  end

  # Every choice names a child kind, with no data and no frame of its own.
  @impl true
  def validate(layer, %{path: path}) do
    cases = get(layer, :cases) || %{}
    on = get(layer, :on)

    on_fault =
      if is_binary(on) or (is_atom(on) and on != nil), do: [], else: [{path ++ [:on], :required}]

    choices =
      Enum.flat_map(if(is_map(cases), do: Enum.sort(cases), else: []), fn {name, choice} ->
        choice_faults(choice, path ++ [:cases, name])
      end) ++
        case get(layer, :else) do
          nil -> []
          choice -> choice_faults(choice, path ++ [:else])
        end

    on_fault ++ choices
  end

  def validate(_layer, _context), do: []

  defp choice_faults(%{} = choice, path) do
    kind = choice |> get(:kind) |> spelled()

    kind_fault =
      if Map.has_key?(@children, kind),
        do: [],
        else: [{path ++ [:kind], {:enum, Map.keys(@children)}}]

    own =
      for key <- [:data, :frame],
          get(choice, key) != nil,
          do: {path ++ [key], {:invalid_for, "choose"}}

    kind_fault ++ own
  end

  defp choice_faults(_choice, path), do: [{path, {:type, :choice}}]

  @doc """
  The coverage of a choose layer node by its slot's schema (§4.15): a declared value of
  `on` with no case and no `else` is `{path ++ [:cases], {:uncovered, values}}`.
  """
  @spec coverage(map(), Schema.t() | nil, list()) :: [Macaw.Layers.Fault.t()]
  def coverage(layer, %Schema{} = schema, path) do
    with field when field != nil <- on(layer),
         nil <- get(layer, :else),
         values when is_list(values) <- Schema.values(schema, field) do
      names = (get(layer, :cases) || %{}) |> Map.keys() |> Enum.map(&spelled/1)

      case Enum.reject(values, &(spelled(&1) in names)) do
        [] -> []
        missing -> [{path ++ [:cases], {:uncovered, missing}}]
      end
    else
      _covered -> []
    end
  end

  def coverage(_layer, _schema, _path), do: []

  @impl true
  def summary(layer, table, model) do
    word =
      case choices(layer) do
        [{_key, choice} | _] -> child_word(layer, choice, table, model)
        [] -> nil
      end

    summary = Summary.of(layer, table, model, word, "y", ["x", "y"])
    picked = picks(layer, table)
    keys = MapSet.new(for {key, _choice} <- choices(layer), do: key)

    drawn =
      for {key, i} <- Enum.with_index(picked),
          MapSet.member?(keys, key),
          into: MapSet.new(),
          do: i

    reach = Enum.filter(summary.reach, &MapSet.member?(drawn, &1))
    %{summary | count: length(reach), reach: reach}
  end

  defp child_word(layer, choice, table, model) do
    case child(layer, choice, nil) do
      {:ok, kind, child} -> kind.summary(child, table, model).kind
      :error -> nil
    end
  end

  @impl true
  def draw(%{} = layer, %Table{} = table, model) do
    picked = picks(layer, table)

    groups =
      for {key, choice} <- choices(layer),
          indices = for({^key, i} <- Enum.with_index(picked), do: i),
          indices != [],
          {:ok, kind, child} <- [child(layer, choice, key)],
          {:ok, group} <- [kind.draw(child, gathered(table, indices), model)] do
        rekeyed(group, List.to_tuple(indices))
      end

    group = Element.group(groups, style: %{class: "mw-layer mw-layer-choose"})
    frame = to_string(Map.get(layer, "frame") || "main")
    {:ok, Hit.key_layer(group, frame, Map.get(layer, "index", 0))}
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # The cases in the order of their names, then `else`.
  defp choices(layer) do
    named = layer |> cases() |> Enum.sort_by(fn {name, _choice} -> spelled(name) end)

    Enum.map(named, fn {name, choice} -> {{:case, spelled(name)}, choice} end) ++
      case Map.get(layer["own"] || %{}, "else") do
        nil -> []
        choice -> [{:else, choice}]
      end
  end

  # Each row's case, read from the `on` column's buffers in one pass, no list of its values
  # built (spec/04 §4.7, macaw_frame#62).
  defp picks(layer, table) do
    cases = cases(layer)

    case Read.name(table, on(layer)) do
      nil ->
        List.duplicate(:else, Table.size(table))

      name ->
        table
        |> Macaw.Frame.Columns.fold(name, [], fn v, acc -> [pick(cases, v) | acc] end)
        |> :lists.reverse()
    end
  end

  defp cases(layer) do
    case Map.get(layer["own"] || %{}, "cases") do
      %{} = cases -> cases
      _none -> %{}
    end
  end

  # The case a value names by its spelling; any other value is `else`'s.
  defp pick(cases, value) when (is_atom(value) and value != nil) or is_binary(value) do
    case Enum.find(Map.keys(cases), &Names.same?(&1, value)) do
      nil -> :else
      name -> {:case, spelled(name)}
    end
  end

  defp pick(cases, value) when is_number(value) do
    spelled = to_string(value)

    case Enum.find(Map.keys(cases), &(spelled(&1) == spelled)) do
      nil -> :else
      name -> {:case, spelled(name)}
    end
  end

  defp pick(_cases, _value), do: :else

  # A choice as a checked layer of its kind: the choose layer's channels with its own over
  # them, in the layer's frame, at its path.
  defp child(layer, %{} = choice, key) do
    case Map.fetch(@children, choice |> get(:kind) |> spelled()) do
      {:ok, kind} ->
        channels =
          Map.merge(
            layer["channels"] || %{},
            Map.new(get(choice, :channels) || %{}, fn {k, v} ->
              {to_string(k), Layer.reading(v)}
            end)
          )

        node =
          choice
          |> Map.new(fn {k, v} -> {to_string(k), v} end)
          |> Map.put("channels", channels)
          |> Map.put("kind", spelled(get(choice, :kind)))

        context = layer["context"] || %{}

        {:ok, checked} =
          Layer.checked(node,
            kind: kind,
            index: layer["index"],
            path: layer["path"] ++ path_of(key),
            theme: context[:theme],
            mode: context[:mode] || :css,
            styles: context[:styles],
            schema: context[:schema],
            served: context[:served],
            resolution: context[:resolution] || 1,
            position: context[:position]
          )

        {:ok, kind, Map.merge(checked, %{"frame" => layer["frame"], "data" => layer["data"]})}

      :error ->
        :error
    end
  end

  defp child(_layer, _choice, _key), do: :error

  defp path_of({:case, name}), do: [:cases, name]
  defp path_of(:else), do: [:else]
  defp path_of(nil), do: []

  # A case's rows as a table of the same columns, read where they lie, never decoded.
  defp gathered(table, indices), do: Macaw.Frame.Columns.gather(table, indices)

  # A case's group with its rows keyed by their index in the choose layer's rows.
  defp rekeyed(%Element{attrs: attrs, children: children} = element, indices) do
    attrs =
      case Map.fetch(attrs, "data-row") do
        {:ok, k} ->
          Map.put(attrs, "data-row", Integer.to_string(elem(indices, String.to_integer(k))))

        :error ->
          attrs
      end

    attrs = attrs |> Map.delete("data-frame") |> Map.delete("data-layer")
    %{element | attrs: attrs, children: Enum.map(children, &rekeyed(&1, indices))}
  end

  defp rekeyed(other, _indices), do: other

  defp on(layer) do
    case Map.get(layer["own"] || %{}, "on") || get(layer, :on) do
      name when is_binary(name) -> name
      name when is_atom(name) and name != nil -> Atom.to_string(name)
      {:field, name} -> to_string(name)
      _none -> nil
    end
  end

  defp get(map, key) when is_map(map), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
  defp get(_map, _key), do: nil

  defp spelled(name) when is_atom(name) and name != nil, do: Atom.to_string(name)
  defp spelled(name), do: name
end
