defmodule Macaw.Frame.Test.Channel do
  @moduledoc false
  # A stand-in kind's channel declaration (04-layer-kinds §1.2): its name, whether it is
  # required, and whether a number may stand in for a field.
  def channel(name, required, opts \\ []),
    do: %{name: name, required: required, constant: Keyword.get(opts, :constant, true)}
end

defmodule Macaw.Frame.Test.Kinds do
  @moduledoc """
  Stand-in layer kinds and coordinate models for the document validator's tests
  (spec/02 §4.1, §5.2, §5.3), shaped as `Macaw.Frame.Layer` and `Macaw.Frame.Coordinates`
  declare them ([04-layer-kinds] §1.1, [03-coordinates] §1.1): the registry the
  validator reads, until proposals #9 and #10 register the real ones.

  `registry/0` is `%{layers: %{name => module}, models: %{name => module}}`, the shape a
  Frame module's registry hands `Macaw.Frame.Document.check/2` as `registry:`.
  """

  alias Macaw.Data.Operations.Option

  @doc "The registry of the first cut's names these stand-ins cover."
  @spec registry() :: %{layers: map(), models: map()}
  def registry do
    %{
      layers: %{
        "line" => __MODULE__.Line,
        "area" => __MODULE__.Area,
        "rect" => __MODULE__.Rect,
        "rule" => __MODULE__.Rule,
        "text" => __MODULE__.Text,
        "band" => __MODULE__.Band,
        "symbol" => __MODULE__.Symbol,
        "rose" => __MODULE__.Rose,
        "needle" => __MODULE__.Needle,
        "tiles" => __MODULE__.Tiles
      },
      models: %{
        "cartesian" => __MODULE__.Cartesian,
        "polar" => __MODULE__.Polar,
        "geographic" => __MODULE__.Geographic,
        "layout" => __MODULE__.Layout,
        "facet" => __MODULE__.Facet
      }
    }
  end

  @doc "The registry with a package's kind listed beside the first cut's."
  @spec with_package() :: %{layers: map(), models: map()}
  def with_package do
    update_in(
      registry(),
      [:layers],
      &Map.put(&1, "my_charts.candlestick", __MODULE__.Candlestick)
    )
  end

  defmodule Line do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2, channel: 3]
    def name, do: :line

    def channels,
      do: [channel("x", true), channel("y", true), channel("series", false, constant: false)]

    def options, do: [{"closed", %Option{type: :boolean, default: false}}]
    def models, do: :any
    def parts, do: [:stroke, :marker]
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: 2 * width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Area do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2, channel: 3]
    def name, do: :area

    def channels,
      do:
        [channel("x", true), channel("y", true)] ++
          for(c <- ~w(x0 x1 y0 y1), do: channel(c, false)) ++
          [channel("series", false, constant: false)]

    def options, do: []
    def models, do: :any
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: 2 * width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Rect do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :rect

    def channels,
      do:
        for(c <- ~w(x0 x1 y0 y1), do: channel(c, true)) ++
          [channel("value", false), channel("series", false)]

    def options, do: [{"corner_radius", %Option{type: :number, default: 0}}]
    def models, do: :any
    def parts, do: [:fill]
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Band do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :band

    def channels,
      do: [
        channel("x0", true),
        channel("x1", true),
        channel("y", false),
        channel("series", false)
      ]

    def options, do: [{"height", %Option{type: :number, default: 20}}]
    def models, do: :any
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Rule do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :rule

    def channels,
      do: [
        channel("x", {:one_of, ["x", "y"]}),
        channel("y", {:one_of, ["x", "y"]}),
        channel("series", false)
      ]

    def options, do: []
    def models, do: :any
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Symbol do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :symbol

    def channels,
      do: [
        channel("x", true),
        channel("y", true),
        channel("value", false),
        channel("series", false)
      ]

    def options, do: []
    def models, do: :any
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Rose do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :rose
    def channels, do: [channel("angle", true), channel("value", false), channel("series", false)]
    def options, do: [{"width", %Option{type: :number}}, {"pad_angle", %Option{type: :number}}]
    def models, do: [:polar]
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Text do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :text

    def channels,
      do: [
        channel("x", true),
        channel("y", true),
        channel("value", false),
        channel("series", false)
      ]

    def options, do: []
    def models, do: :any
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg]
  end

  defmodule Needle do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :needle
    def channels, do: [channel("x", true), channel("y", false), channel("series", false)]
    def options, do: [{"width", %Option{type: :number, default: 6}}]
    def models, do: [:polar]
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg, :canvas, :binary]
  end

  defmodule Tiles do
    @moduledoc false
    import Macaw.Frame.Document.Schema.Spec, only: [spec: 4]
    def name, do: :tiles
    def channels, do: []
    def options, do: []
    def models, do: [:geographic]
    def keys, do: [spec("tiles", :term, :content, required: true)]
    def budget(_layer, _width), do: nil
    def targets, do: [:svg]
    def order, do: :beneath

    # Its proxy route (04 §1.1 `assets/1`): the design's template, one image type.
    def assets(layer) do
      tiles = Map.get(layer, "tiles") || Map.get(layer, :tiles) || %{}
      url = Map.get(tiles, :url) || Map.get(tiles, "url")
      template = if is_struct(url, Macaw.Layers.Url), do: Macaw.Layers.Url.text(url), else: url
      %{proxy_routes: [%{name: "tiles", url: template, types: ["image/png"]}], hooks: []}
    end

    # The tiles kind's own check (spec/02 §5.3): a url and an attribution.
    def validate(layer, %{path: path}) do
      tiles = Map.get(layer, "tiles") || Map.get(layer, :tiles) || %{}
      url = Map.get(tiles, :url) || Map.get(tiles, "url")
      attribution = Map.get(tiles, :attribution) || Map.get(tiles, "attribution")

      url_fault =
        if is_struct(url, Macaw.Layers.Url),
          do: [],
          else: [{path ++ ["tiles", :url], {:type, :url}}]

      attribution_fault =
        if is_binary(attribution) and attribution != "",
          do: [],
          else: [{path ++ ["tiles", :attribution], :required}]

      url_fault ++ attribution_fault
    end
  end

  defmodule Candlestick do
    @moduledoc false
    import Macaw.Frame.Test.Channel, only: [channel: 2]
    def name, do: :"my_charts.candlestick"
    def channels, do: for(c <- ~w(x open close low high), do: channel(c, true))
    def options, do: []
    def models, do: [:cartesian]
    def validate(_layer, _context), do: []
    def budget(_layer, width), do: width
    def targets, do: [:svg]
  end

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
