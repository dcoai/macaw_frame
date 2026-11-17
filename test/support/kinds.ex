defmodule Macaw.Frame.Test.Kinds do
  @moduledoc """
  The registries the document's tests validate and compile through (spec/02 §4.1, §5.2,
  §5.3): macaw_frame's own layer kinds (`Macaw.Frame.Layers.document/1`) beside stand-in
  coordinate models that declare only the keys the validator's tests read, and, for a
  package's kind, `with_package/0` adding a test package's `"my_charts.candlestick"`.

  `registry/0` is `%{layers: %{name => module}, models: %{name => module}, operations:
  registry}`, the shape a Frame module's registry hands `Macaw.Frame.Document.check/2` as
  `registry:`.
  """

  @doc "macaw_frame's own registry: its sixteen kinds and five models."
  @spec registry() :: %{layers: map(), models: map(), operations: term()}
  def registry do
    {:ok, registry} = Macaw.Frame.Layers.document([])
    %{registry | models: models()}
  end

  defp models do
    %{
      "cartesian" => __MODULE__.Cartesian,
      "polar" => __MODULE__.Polar,
      "geographic" => __MODULE__.Geographic,
      "layout" => __MODULE__.Layout,
      "facet" => __MODULE__.Facet
    }
  end

  @doc "The registry with a package's kind listed beside the first cut's."
  @spec with_package() :: %{layers: map(), models: map(), operations: term()}
  def with_package do
    {:ok, registry} = Macaw.Frame.Layers.document([__MODULE__.MyCharts])
    %{registry | models: models()}
  end

  alias Macaw.Data.Operations.Option

  defmodule Cartesian do
    @moduledoc false
    def name, do: :cartesian
    def keys, do: [{"viewport", %Option{type: :term}}]
    def validate(_frame, _context), do: []
  end

  defmodule Polar do
    @moduledoc false
    def name, do: :polar
    def keys, do: []
    def validate(_frame, _context), do: []
  end

  defmodule Geographic do
    @moduledoc false
    def name, do: :geographic
    def keys, do: [{"projection", %Option{type: :term}}, {"fit", %Option{type: :term}}]
    def validate(_frame, _context), do: []
  end

  defmodule Layout do
    @moduledoc false
    def name, do: :layout
    def keys, do: [{"layout", %Option{type: :term, required: true}}]
    def validate(_frame, _context), do: []
  end

  defmodule Facet do
    @moduledoc false
    def name, do: :facet
    def keys, do: [{"facet", %Option{type: :term, required: true}}]
    def validate(_frame, _context), do: []
  end

  defmodule MyCharts do
    @moduledoc false
    # A package of one kind, named with its prefix.
    def __members__, do: [Macaw.Frame.Test.Kinds.Candlestick]
  end

  defmodule Candlestick do
    @moduledoc false
    use Macaw.Frame.Layer

    alias Macaw.Frame.Layer.{Channel, Draw, Summary}

    @impl true
    def name, do: :"my_charts.candlestick"
    @impl true
    def channels, do: for(c <- ~w(x open close low high), do: Channel.new(c, required: true))
    @impl true
    def options, do: []
    @impl true
    def models, do: [:cartesian]
    @impl true
    def paint, do: :fill
    @impl true
    def targets, do: [:svg]
    @impl true
    def summary(_layer, _table, _model), do: %Summary{kind: "candlestick chart"}
    @impl true
    def draw(layer, table, model), do: Draw.group(Draw.context(layer, table, model), [])
  end
end

defmodule Macaw.Frame.Test.Spatial do
  @moduledoc """
  A stand-in for macaw_frame's spatial transforms (spec/02 §5.4, 04-layer-kinds §7.2): a
  package whose one member, `treemap`, declares `needs: [:frame]`, as the real layouts do
  when proposal #10 lists them in macaw_frame's package.
  """

  @doc "The package's members."
  def __members__, do: [__MODULE__.Treemap]

  @doc "The operations registry of macaw_data's package and this one."
  def registry do
    {:ok, registry} = Macaw.Data.Operations.registry([__MODULE__])
    registry
  end

  defmodule Treemap do
    @moduledoc false
    @behaviour Macaw.Data.Transform
    alias Macaw.Data.Operations.Option

    @impl true
    def name, do: "treemap"
    @impl true
    def options, do: [{"padding", %Option{type: :number, default: 0}}]
    @impl true
    def needs, do: [:frame]
    @impl true
    def outputs(_node, columns),
      do: columns ++ [{"x0", :number}, {"x1", :number}, {"y0", :number}, {"y1", :number}]

    @impl true
    def run(_node, table, _context), do: table
    @impl true
    def class(_node), do: :row
  end
end
