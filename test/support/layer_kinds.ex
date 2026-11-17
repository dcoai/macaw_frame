defmodule Macaw.Frame.Test.LayerKinds do
  @moduledoc """
  Test layer kinds (spec/04 §1, §3): `Dot`, a kind of the contract's shape written against
  the behavior alone (a disc per row), and one kind built to break each check of the layer
  kit, each `Dot` but for the one thing it breaks. `Package` lists `Dot`; `Twins` lists a
  second kind named `dot`.
  """

  alias Macaw.Data.Operations.Option

  @doc "The package's members: the dot kind."
  def __members__, do: [__MODULE__.Dot, __MODULE__.Gauge]

  defmodule Twins do
    @moduledoc false
    def __members__, do: [Macaw.Frame.Test.LayerKinds.Twin]
  end

  defmodule Behaviorless do
    @moduledoc false
    def __members__, do: [Enum]
  end

  defmodule Dot do
    @moduledoc false
    use Macaw.Frame.Layer

    alias Macaw.Data.Table
    alias Macaw.Draw.IR.Element
    alias Macaw.Frame.{Hit, Layer}
    alias Macaw.Frame.Layer.{Channel, Read, Summary, Tooltip}
    alias Macaw.Layers.Theme

    @impl true
    def name, do: :dot

    @impl true
    def channels,
      do: [
        Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
        Channel.new("y", required: true, family: "y", types: [:number]),
        Channel.new("series", role: :series)
      ]

    @impl true
    def options, do: [{"radius", %Option{type: :number, default: 3}}]

    @impl true
    def models, do: :any

    @impl true
    def paint, do: :fill

    @impl true
    def summary(layer, %Table{} = table, model) do
      read = Read.pixels(layer, table, model)
      placed = Read.zip(read, ["x", "y"], ["x", "y"])
      indices = Enum.map(placed, &elem(&1, 0))

      %Summary{
        kind: "dot plot",
        count: length(placed),
        series: read |> Read.get("series") |> Enum.reject(&is_nil/1) |> Enum.uniq(),
        extremes:
          Summary.extremes(
            Read.field(table, field(layer, "y")),
            Read.get(read, "series"),
            [nil],
            "y"
          ),
        reach: indices
      }
    end

    def summary(_layer, _table, _model), do: %Summary{kind: "dot plot"}

    @impl true
    def draw(layer, %Table{} = table, model) when is_map(layer) do
      read = Read.pixels(layer, table, model)
      r = layer |> Map.get("options", %{}) |> Map.get("radius", 3)
      series = Read.get(read, "series")
      tooltip = Map.get(layer, "tooltip")
      rows = if Tooltip.whole_row?(tooltip), do: rows(table, read), else: nil

      circles =
        for {i, x, y} <- Read.zip(read, ["x", "y"], ["x", "y"]) do
          Element.circle(x, y, r * 1.0)
          |> Hit.key_row(i)
          |> stamp(Enum.at(series, i))
          |> Tooltip.element(if(rows, do: Enum.at(rows, i), else: %{}), tooltip, nil)
        end

      group =
        Element.group(circles,
          style: Map.merge(%{class: "mw-layer mw-layer-dot"}, paint_of(layer)),
          attrs: Tooltip.group(tooltip)
        )

      {:ok, Hit.key_layer(group, to_string(Map.get(layer, "frame") || "main"), layer["index"])}
    end

    def draw(_layer, _table, _model), do: {:error, [{[:table], {:type, :table}}]}

    defp rows(table, read), do: Read.rows_at(table, Enum.to_list(0..(read.count - 1)//1))

    defp stamp(element, nil), do: element
    defp stamp(element, value), do: Element.put_attr(element, "data-series", to_string(value))

    defp paint_of(layer) do
      context = Map.get(layer, "context", %{})
      theme = Map.get(context, :theme) || Theme.default()

      case Map.get(Map.get(layer, "style", %{}), :fill) do
        nil ->
          {:ok, color} = Theme.resolve(theme, {:series, Map.get(context, :position, 1)}, :css)
          %{fill: color}

        fill ->
          %{fill: fill}
      end
    end

    defp field(layer, channel) do
      case layer |> Map.get("channels", %{}) |> Map.get(channel) do
        {:field, f} -> f
        _other -> nil
      end
    end

    @doc false
    def fixtures do
      [
        %{
          name: "dots",
          layer: %{kind: "dot", channels: %{"x" => "t", "y" => "v", "series" => "s"}},
          model: %{
            kind: "cartesian",
            scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
          },
          rows: [
            %{"t" => 0, "v" => 1, "s" => "a"},
            %{"t" => 1, "v" => 3, "s" => "b"},
            %{"t" => 2, "v" => 2, "s" => nil}
          ],
          schema: nil,
          size: {200, 100}
        }
      ]
    end

    @doc false
    def layer(node, opts \\ []), do: Layer.checked(node, Keyword.put(opts, :kind, __MODULE__))
  end

  defmodule Twin do
    @moduledoc false
    # Every callback, and the dot's name.
    def name, do: :dot

    for {fun, arity} <- Macaw.Frame.Layer.callbacks(), fun != :name do
      args = for i <- 1..arity//1, do: Macro.var(:"_arg#{i}", __MODULE__)
      def unquote(fun)(unquote_splicing(args)), do: nil
    end
  end

  # -- kinds that break one check each (§3) ---------------------------------------------------

  defmodule Base do
    @moduledoc false
    # A kind delegating every callback to `Dot` except those it defines itself.
    defmacro __using__(opts) do
      own = Keyword.get(opts, :except, [])

      [quote(do: @behaviour(Macaw.Frame.Layer))] ++
        for {fun, arity} <- Macaw.Frame.Layer.callbacks() ++ [fixtures: 0],
            fun not in own do
          args = Macro.generate_arguments(arity, __MODULE__)

          quote do
            def unquote(fun)(unquote_splicing(args)),
              do: Macaw.Frame.Test.LayerKinds.Dot.unquote(fun)(unquote_splicing(args))
          end
        end
    end
  end

  defmodule Gauge do
    @moduledoc false
    # A dot drawn in a polar frame only, with a check of its own.
    use Base, except: [:name, :models, :validate]
    def name, do: :gauge
    def models, do: [:polar]
    def validate(_layer, %{path: path}), do: [{path ++ [:options], :own_check}]
  end

  defmodule BadDeclarations do
    @moduledoc false
    use Base, except: [:channels]
    alias Macaw.Frame.Layer.Channel
    def channels, do: [%Channel{name: "x", required: true, role: :sideways}, Channel.new("y")]
  end

  defmodule BadValidation do
    @moduledoc false
    use Base, except: [:validate]
    def validate(_layer, %{path: path}), do: [{path ++ [:channels], :always}]
  end

  defmodule Socketed do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      {:ok, group} = Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
      {:ok, Macaw.Draw.IR.Element.put_attr(group, "phx-hook", "Dot")}
    end
  end

  defmodule Overbudget do
    @moduledoc false
    use Base, except: [:budget]
    def budget(_layer, width), do: max(1000 - width, 1)
  end

  defmodule Miscounted do
    @moduledoc false
    use Base, except: [:summary]

    def summary(layer, table, model),
      do: %{Macaw.Frame.Test.LayerKinds.Dot.summary(layer, table, model) | count: 99}
  end

  defmodule Literal do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      {:ok, group} = Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
      {:ok, %{group | style: Map.put(group.style, :fill, "#ff0000")}}
    end
  end

  defmodule Inline do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      {:ok, group} = Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
      {:ok, Macaw.Draw.IR.Element.put_attr(group, "style", "opacity:1")}
    end
  end

  defmodule Rowwise do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      {:ok, _rows} = Macaw.Data.Table.rows(table)
      Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
    end
  end

  defmodule Decoding do
    @moduledoc false
    use Base, except: [:draw]

    # Decodes the number it places, where its kind reads it packed (spec/04 §3, :no_decode).
    def draw(layer, table, model) do
      _values = Macaw.Frame.Columns.read(table, "v")
      Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
    end
  end

  defmodule Seriesless do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      {:ok, group} = Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)

      children =
        Enum.map(group.children, fn child ->
          %{child | attrs: Map.delete(child.attrs, "data-series")}
        end)

      {:ok, %{group | children: children}}
    end
  end

  defmodule Raising do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      if Macaw.Data.Table.size(table) == 0, do: raise(ArgumentError, "no rows")
      Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
    end
  end

  defmodule Wobbly do
    @moduledoc false
    use Base, except: [:draw]

    def draw(layer, table, model) do
      layer = put_in(layer, ["options", "radius"], 4)
      Macaw.Frame.Test.LayerKinds.Dot.draw(layer, table, model)
    end
  end
end

defmodule Macaw.Frame.Test.LayerKinds.More do
  @moduledoc false
  # A second package of one kind, `pin`.
  def __members__, do: [__MODULE__.Pin]

  defmodule Pin do
    @moduledoc false
    use Macaw.Frame.Test.LayerKinds.Base, except: [:name]
    def name, do: :pin
  end
end

defmodule Macaw.Frame.Test.LayerKinds.Disc do
  @moduledoc false
  # A disc per row drawn through the shared rules (spec/04 §1.7, §1.8): a closed, filled
  # kind with its anchor at the center and its diameter as its extent.
  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :disc
  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: [{"radius", %Option{type: :number, default: 3}}]
  @impl true
  def models, do: :any
  @impl true
  def paint, do: :fill
  @impl true
  def closed?, do: true
  @impl true
  def summary(_layer, _table, _model), do: %Summary{kind: "disc plot"}

  @impl true
  def draw(layer, table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    r = layer["options"]["radius"] * 1.0

    children =
      for {i, x, y, s} <- Read.zip(read, ["x", "y", "series"], ["x", "y"]) do
        %{element: Element.circle(x, y, r), row: i, series: s, anchor: {x, y}, extent: 2 * r}
      end

    Draw.group(ctx, children)
  end
end
