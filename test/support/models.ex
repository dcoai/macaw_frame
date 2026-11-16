defmodule Macaw.Frame.Test.Models do
  @moduledoc """
  A package of test coordinate models (spec/03 §1.3): `Grid`, a model of the second
  cut's layout shape (positions on a grid of lanes, as a swimlane or a Gantt grid lays
  them), written against the behavior alone, and `Twin`, a second module naming `:grid`.
  """

  @doc "The package's members: the grid model."
  def __members__, do: [__MODULE__.Grid]

  defmodule Twins do
    @moduledoc false
    def __members__, do: [Macaw.Frame.Test.Models.Twin]
  end

  defmodule Grid do
    @moduledoc false
    # Lanes down, steps across: `x` reads `step`, `y` reads `lane`, a band each.
    @behaviour Macaw.Frame.Coordinates

    alias Macaw.Draw.Scale
    alias Macaw.Frame.Coordinates.{Common, Model}

    @impl true
    def name, do: :grid
    @impl true
    def keys, do: []
    @impl true
    def validate(_frame, _context), do: []

    @impl true
    def channel_scale(channel, _kind, _frame) when channel in ["x", "x0", "x1"], do: "step"
    def channel_scale(channel, _kind, _frame) when channel in ["y", "y0", "y1"], do: "lane"
    def channel_scale("series", _kind, _frame), do: "color"
    def channel_scale(_channel, _kind, _frame), do: :pixels

    @impl true
    def auto_range("step", _node, plot), do: {:ok, [0, plot.width]}
    def auto_range("lane", _node, plot), do: {:ok, [0, plot.height]}
    def auto_range(_name, _node, _plot), do: :none

    @impl true
    def realize(frame, inputs, opts),
      do:
        Common.realize(
          __MODULE__,
          frame,
          inputs,
          opts,
          %{top: 0, right: 0, bottom: 0, left: 0},
          fn _ -> {:ok, %{}} end
        )

    @impl true
    def context(%Model{plot: plot}),
      do: %{
        frame: %{
          width: plot.width,
          height: plot.height,
          center: [plot.width / 2, plot.height / 2]
        }
      }

    @impl true
    def place(%Model{scales: scales}, {step, lane}) do
      with %{} = x <- Map.get(scales, "step"),
           %{} = y <- Map.get(scales, "lane"),
           px when is_number(px) <- Scale.apply(x, step),
           py when is_number(py) <- Scale.apply(y, lane),
           do: {px, py},
           else: (_ -> nil)
    end

    def place(_model, _point), do: nil

    @impl true
    def bend(_model, element), do: element
    @impl true
    def furniture(model, opts), do: Macaw.Frame.Furniture.cartesian(model, opts)
    @impl true
    def clip(%Model{plot: plot}), do: {:rect, 0, 0, plot.width, plot.height}
    @impl true
    def invert(_model, _pixel), do: :none
    @impl true
    def writes(_model), do: %{}
    @impl true
    def local(_model), do: %{}
    @impl true
    def gesture(_model, _gesture), do: :none
    @impl true
    def summary(_model), do: %{kind: "grid", axes: []}
  end

  defmodule Twin do
    @moduledoc false
    # Every callback, and the grid's name.
    def name, do: :grid

    for {fun, arity} <- Macaw.Frame.Coordinates.callbacks(), fun != :name do
      args = for i <- 1..arity//1, do: Macro.var(:"_arg#{i}", __MODULE__)
      def unquote(fun)(unquote_splicing(args)), do: nil
    end
  end
end
