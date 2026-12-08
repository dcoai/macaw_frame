defmodule Macaw.Frame.Layers.Text do
  @moduledoc """
  The `text` kind (spec/04 §4.14), copied from visualize's `Visualize.Chart.Mark.Generic`
  text.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `value` | text | any | |
  | `series` | series | category, text, number | |
  | `rotate` | angle (degrees clockwise from up, read raw) | number | |

  Targets: `[:svg]`. Parts: `fill`, `stroke` (halo), `font`, `text`. One text per row at its
  position: its content the layer's `label` text read from the row, else `value` as a
  string, anchored by the label's `anchor` and turned about its position by `rotate` when the row reads a number, in the layer's own style (a text layer is its
  label). A constant position feeds its scale's domain and is reported as `{:feeds_domain,
  scale, n}`: a text that should stand at an edge reads `{:scale, :min}` or
  `{:scale, :max}` (`warnings/2`). Budget: `w`. Auxiliary.
  """

  use Macaw.Frame.Layer

  alias Macaw.Frame.Layer.{Channel, Draw, Label, Read, Summary}

  @impl true
  def name, do: :text

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
      Channel.new("value", role: :text),
      Channel.new("series", role: :series),
      Channel.new("rotate", role: :angle, types: [:number])
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:fill, :stroke, :font, :text]

  @impl true
  def paint, do: :fill

  @impl true
  def targets, do: [:svg]

  @impl true
  def extent(_element, _at), do: :none

  @doc """
  The warnings of a text layer node at `path` (§4.14): a constant position feeds its
  scale's domain and is reported as `{:feeds_domain, family, n}` at its channel, a warning
  the Frame carries, never a refusal.
  """
  @spec warnings(map(), list()) :: [Macaw.Base.Fault.t()]
  def warnings(layer, path) when is_map(layer) do
    channels = Map.get(layer, :channels) || Map.get(layer, "channels") || %{}

    for {name, n} <- channels,
        to_string(name) in ["x", "y"],
        is_number(n),
        do: {path ++ [:channels, to_string(name)], {:feeds_domain, to_string(name), n}}
  end

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, nil, nil, ["x", "y"], auxiliary: true)

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    points = Read.zip(read, ["x", "y", "value", "series", "rotate"], ["x", "y"])
    label = Map.get(layer, "label") || %{}
    own = Map.merge(label, %{"style" => layer["style"] || %{}, "node" => %{}})
    rows = rows(label, table, Enum.map(points, &elem(&1, 0)))
    ctx = %{ctx | label: Map.put_new(own, "anchor", :middle)}

    children =
      for {i, x, y, value, s, turn} <- points,
          content = content(label, Map.get(rows, i, %{}), value),
          element = Label.element(ctx, %{element: nil}, {x, y}, content),
          element != nil do
        %{
          element:
            %{element | style: Map.put(element.style, :class, "mw-layer-text")} |> turned(turn),
          row: i,
          series: s,
          anchor: nil
        }
      end

    Draw.group(%{ctx | label: nil}, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # A row's rotation turns its text about the text's own position, after any rotation
  # the label asks (degrees clockwise from up).
  defp turned(%{attrs: %{x: x, y: y}} = element, turn) when is_number(turn) and turn != 0 do
    base = element.transform || Macaw.Draw.IR.Transform.new()
    %{element | transform: Macaw.Draw.IR.Transform.rotate(base, turn, x, y)}
  end

  defp turned(element, _turn), do: element

  defp content(%{"text" => text}, row, _value) when text != nil, do: Label.text(text, row)
  defp content(_label, _row, nil), do: ""
  defp content(_label, _row, value), do: to_string(value)

  defp rows(label, table, indices) do
    case Label.fields(label) do
      [] ->
        %{}

      fields ->
        sorted = indices |> Enum.uniq() |> Enum.sort()

        columns =
          for f <- fields, do: {f, Macaw.Frame.Columns.pick(table, Read.name(table, f), sorted)}

        sorted
        |> Enum.with_index()
        |> Map.new(fn {i, k} -> {i, Map.new(columns, fn {f, c} -> {f, elem(c, k)} end)} end)
    end
  end
end
