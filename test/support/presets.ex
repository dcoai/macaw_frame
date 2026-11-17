defmodule Macaw.Frame.Test.Presets do
  @moduledoc """
  A package of test presets (spec/02 §14): `BarChart`, a design fragment with its `fill`
  variable declared, as the catalog's presets will be (#13); `Twins` a second package
  whose member claims the same name.
  """

  alias Macaw.Layers.Var

  @doc "The package's members."
  def __members__, do: [__MODULE__.BarChart]

  defmodule Twins do
    @moduledoc false
    def __members__, do: [Macaw.Frame.Test.Presets.OtherBars]
  end

  defmodule BarChart do
    @moduledoc false
    @behaviour Macaw.Frame.Preset

    @impl true
    def name, do: "bar_chart"
    @impl true
    def doc, do: "bars of a category's count"

    @impl true
    def fragment do
      %{
        slots: %{"bars" => %{fields: ["x", "y"]}},
        vars: %{"fill" => %{type: :color, default: {:color, "neutral"}}},
        frames: %{
          "main" => %{
            kind: "cartesian",
            scales: %{
              "x" => %{kind: :band, padding: 0.2},
              "y" => %{kind: :linear, domain: [0, :auto]}
            }
          }
        },
        layers: [
          %{
            kind: "rect",
            data: "bars",
            channels: %{"x0" => "x", "x1" => "x", "y0" => 0, "y1" => "y"},
            style: %{fill: %{type: :solid, color: %Var{name: "fill"}}}
          }
        ]
      }
    end
  end

  defmodule OtherBars do
    @moduledoc false
    @behaviour Macaw.Frame.Preset
    @impl true
    def name, do: "bar_chart"
    @impl true
    def doc, do: "another package's bars"
    @impl true
    def fragment, do: Macaw.Frame.Test.Presets.BarChart.fragment()
  end
end
