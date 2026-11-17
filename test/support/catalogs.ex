defmodule Macaw.Frame.Test.Catalogs do
  @moduledoc """
  Test catalog fragments (spec/13 §1): a package holding `Gauge`, a fragment with a
  required parameter; `Twins`, a package whose member claims `"charts.line"` again;
  `Broken`, a module breaking the behavior's rules; and `Moved`, a package listing the
  first cut's charts again, as a namespace moved to a package of its own would.
  """

  alias Macaw.Layers.Var

  @doc "The package's members."
  def __members__, do: [__MODULE__.Meter]

  defmodule Twins do
    @moduledoc false
    def __members__, do: [Macaw.Frame.Test.Catalogs.OtherLine]
  end

  defmodule Moved do
    @moduledoc false
    def __members__, do: Macaw.Frame.Package.catalogs()
  end

  defmodule Meter do
    @moduledoc false
    use Macaw.Frame.Catalog.Build,
      id: "charts.test_meter",
      doc: "a bar per reading, its unit required"

    @impl true
    def parameters,
      do: [
        param("unit", :text, :required, "the readings' unit"),
        param("ceiling", :number, 100, "the y domain's top")
      ]

    @impl true
    def slots, do: %{"data" => %{requires: %{"x" => role(:category), "y" => role(:number)}}}

    @impl true
    def fragment do
      %{
        vars: vars(parameters()),
        slots: slot_nodes(slots()),
        frames: %{
          "main" => %{
            kind: "cartesian",
            scales: %{
              "x" => %{kind: :band, padding: 0.2},
              "y" => %{kind: :linear, domain: [0, var("ceiling")]}
            }
          }
        },
        layers: [
          %{
            kind: "rect",
            data: "data",
            channels: %{"x0" => "x", "x1" => "x", "y0" => 0, "y1" => "y"}
          }
        ],
        labels: [%{anchor: {:axis, "y"}, text: "in \#{var(unit)}"}]
      }
    end

    @impl true
    def fixtures, do: [fixture("charts.test_meter", bind: %{"unit" => "ms"})]
  end

  defmodule OtherLine do
    @moduledoc false
    use Macaw.Frame.Catalog.Build, id: "charts.line", doc: "another package's line"

    @impl true
    def parameters, do: []
    @impl true
    def slots, do: %{}
    @impl true
    def fragment, do: %{frames: %{"main" => %{kind: "cartesian"}}}
    @impl true
    def fixtures, do: [fixture("other", [])]
  end

  defmodule Broken do
    @moduledoc false
    use Macaw.Frame.Catalog.Build, id: "maps.broken", doc: "breaks every rule it can"

    @impl true
    def parameters, do: [param("unused", :number, 1, "used nowhere")]
    @impl true
    def slots, do: %{}

    @impl true
    def fragment do
      %{
        vars: %{},
        frames: %{"main" => %{kind: "cartesian", margin: %Var{name: "loose"}}},
        meta: %{name: &Kernel.to_string/1}
      }
    end

    @impl true
    def fixtures, do: []
  end
end
