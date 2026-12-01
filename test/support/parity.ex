defmodule Macaw.Frame.Test.Parity do
  @moduledoc """
  The parity gate's scenes and its recorded target (spec/12 §7). Each of the Frame's own
  fixtures (`Macaw.Frame.Fixtures.frame/0`, spec/12 §1.3) and the 50 × 50 grid (§5.1)
  were drawn once through visualize, at the commit the record names, by a hand-written
  design that draws the same picture (#136: the designs are `parity/` at 97f4699, how
  they were recorded is on the issue). What visualize counted and drew is held in `test/support/parity/`:
  `visualize.exs`, its reductions and wire bytes with their provenance, and `svg/`, its
  still picture of each scene. visualize is not a dependency of any kind.

  `frame_svg/1` draws a scene's still picture at 700 × 450 as a standalone SVG, colors
  written as literals (a `var(--name, fallback)` is its fallback, the theme's literal),
  the form visualize's pictures were recorded in, so the raster check compares the marks.
  """

  alias Macaw.Component.Context
  alias Macaw.Frame.{Fixtures, Value}

  @dir Path.expand("parity", __DIR__)
  @record Path.join(@dir, "visualize.exs")
  @external_resource @record
  {record, _binding} = Code.eval_file(@record)
  @recorded record

  @size {700, 450}
  @t0 ~U[2026-01-01 00:00:00Z]

  @doc """
  What visualize counted, recorded once: `provenance` (the commits and toolchain it ran
  on), `scenes` (each fixture's `compile`, `still` and `tick` reductions), `grid_move` by
  `{rows, cols}`, `grid_wire` in bytes and `live_frame`.
  """
  @spec recorded() :: map()
  def recorded, do: @recorded

  @doc "visualize's recorded standalone SVG of a scene, by name."
  @spec visualize_svg(String.t()) :: String.t()
  def visualize_svg(name), do: File.read!(Path.join([@dir, "svg", "#{name}.svg"]))

  @doc "The scenes: the recorded ones, by the Frame fixture's name, in the fixtures' order."
  @spec names() :: [String.t()]
  def names, do: for(%{name: n} <- Fixtures.frame(), Map.has_key?(@recorded.scenes, n), do: n)

  @doc "A scene: `%{name, fixture}`."
  @spec pair(String.t()) :: map()
  def pair(name) do
    {:ok, fixture} = Fixtures.fixture(name)
    %{name: name, fixture: fixture}
  end

  @doc "The still size of every scene."
  @spec size() :: {pos_integer(), pos_integer()}
  def size, do: @size

  @doc "The Frame's context for a scene at the still size, in `mode`."
  @spec context(map(), atom()) :: Context.t()
  def context(%{fixture: fixture}, mode \\ :socketless) do
    {:ok, context} =
      Context.new(
        mode: mode,
        instance: "parity",
        size: @size,
        now: @t0,
        bindings: fixture.bindings,
        schemas: fixture.schemas
      )

    context
  end

  @doc "The Frame of a scene, initialized and given its deliveries."
  @spec frame(map(), atom()) :: Value.t()
  def frame(%{fixture: fixture} = pair, mode \\ :socketless) do
    fixture.deliveries
    |> Enum.sort()
    |> Enum.reduce(Macaw.Frame.init(fixture.settings, context(pair, mode)), fn {s, d}, v ->
      Value.delivery(v, s, d)
    end)
  end

  @doc "The Frame's still picture of a scene as a standalone SVG, colors literal."
  @spec frame_svg(map()) :: String.t()
  def frame_svg(pair), do: pair |> frame() |> then(& &1.drawing.svg) |> standalone()

  @doc "A drawing's markup in an `<svg>` root of `size`, every `var(--x, f)` as `f`."
  @spec standalone(iodata(), {pos_integer(), pos_integer()}) :: String.t()
  def standalone(markup, {w, h} \\ @size) do
    inner = markup |> IO.iodata_to_binary() |> literal()

    ~s(<svg xmlns="http://www.w3.org/2000/svg" width="#{w}" height="#{h}" ) <>
      ~s(viewBox="0 0 #{w} #{h}" font-family="DejaVu Sans">#{inner}</svg>)
  end

  # A theme color's fallback for its reference, and a moving color's `oklch(from c …)`
  # (spec/10 §5, the Frame's `:css` motion) as `c`, the color it stands still at.
  defp literal(svg) do
    svg
    |> then(&Regex.replace(~r/var\(--[\w-]+,\s*([^)]+)\)/, &1, "\\1"))
    |> then(&Regex.replace(~r/oklch\(from\s+([^ )]+)\s+l c h \/ alpha\)/, &1, "\\1"))
  end
end
