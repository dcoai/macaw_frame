defmodule Macaw.Frame.Test.Kinds do
  @moduledoc """
  The registries the document's tests validate and compile through (spec/02 §4.1, §5.2,
  §5.3): macaw_frame's own layer kinds and coordinate models
  (`Macaw.Frame.Layers.document/1`), and, for a package's kind, `with_package/0` adding a
  test package's `"my_charts.candlestick"`.

  `registry/0` is `%{layers: %{name => module}, models: %{name => module}, operations:
  registry}`, the shape a Frame module's registry hands `Macaw.Frame.Document.check/2` as
  `registry:`.
  """

  @doc "macaw_frame's own registry: its sixteen kinds and five models."
  @spec registry() :: %{layers: map(), models: map(), operations: term()}
  def registry do
    {:ok, registry} = Macaw.Frame.Layers.document([])
    registry
  end

  @doc "The registry with a package's kind listed beside the first cut's."
  @spec with_package() :: %{layers: map(), models: map(), operations: term()}
  def with_package do
    {:ok, registry} = Macaw.Frame.Layers.document([__MODULE__.MyCharts])
    registry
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
