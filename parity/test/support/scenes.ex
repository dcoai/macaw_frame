defmodule Macaw.Frame.Parity.Scenes do
  @moduledoc """
  The parity scenes (macaw_frame spec/12 §7): each of the Frame's own fixtures
  (`Macaw.Frame.Fixtures.frame/0`, spec/12 §1.3) and the 50 × 50 grid (§5.1), paired with
  the visualize design that draws the same picture, written by hand here (migrating
  designs is out of scope, spec/00). Both sides read the same data: the fixture's own
  deliveries, which visualize binds as its sources.

  `frame_svg/1` and `visualize_svg/1` draw a pair's still picture at 700 × 450 as a
  standalone SVG, each library's colors written as literals (a `var(--name, fallback)`
  is its fallback, the theme's literal), so the raster check compares the marks drawn.
  """

  alias Macaw.Component.Context
  alias Macaw.Data.Delivery
  alias Macaw.Frame.{Fixtures, Value}

  @size {700, 450}
  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 20, right: 20, bottom: 30, left: 40}

  @doc "The pairs, by the Frame fixture's name."
  @spec names() :: [String.t()]
  def names, do: Enum.map(Fixtures.frame(), & &1.name)

  @doc "A pair: `%{name, fixture, design}`, the Frame's fixture and visualize's design."
  @spec pair(String.t()) :: map()
  def pair(name) do
    {:ok, fixture} = Fixtures.fixture(name)
    %{name: name, fixture: fixture, design: design(name)}
  end

  @doc "The pairs, in the fixtures' order."
  @spec pairs() :: [map()]
  def pairs, do: Enum.map(names(), &pair/1)

  @doc "The still size of every scene."
  @spec size() :: {pos_integer(), pos_integer()}
  def size, do: @size

  # -- visualize's designs, one per fixture --------------------------------------------------

  defp cartesian(scales), do: %{kind: :cartesian, margin: @margin, scales: scales}
  defp y_zero, do: %{kind: :linear, domain: [0, :auto], nice: true}

  defp series(name, type, extra \\ %{}) do
    Map.merge(
      %{
        version: 3,
        meta: %{name: name},
        sources: %{series: %{fields: [:t, :v]}},
        frames: %{main: cartesian(%{x: %{kind: :time}, y: y_zero()})},
        marks: [%{type: type, data: :series, channels: %{x: :t, y: :v}}],
        labels: [%{anchor: :title, text: ["Load"]}]
      },
      extra
    )
  end

  @doc "visualize's design of a scene, by the Frame fixture's name."
  @spec design(String.t()) :: map()
  def design("line"), do: series("line", :line)
  def design("line other data"), do: series("line", :line)
  def design("area"), do: series("area", :area)
  def design("brush"), do: series("brush", :line, %{interaction: %{brush: :x}})
  def design("synced"), do: series("synced", :line)
  def design("canvas"), do: series("canvas", :line)

  def design("variable") do
    series("variable", :line, %{
      vars: %{unit: %{default: "ms"}},
      labels: [%{anchor: {:axis, :y}, text: [Visualize.Chart.var(:unit)]}]
    })
  end

  def design("two slots") do
    %{
      version: 3,
      meta: %{name: "two slots"},
      sources: %{series: %{fields: [:t, :v]}, events: %{fields: [:at, :sha]}},
      frames: %{main: cartesian(%{x: %{kind: :time}, y: y_zero()})},
      marks: [
        %{type: :line, data: :series, channels: %{x: :t, y: :v}},
        %{
          type: :rule,
          data: :events,
          channels: %{x: :at},
          label: %{text: ["deploy ", {:field, :sha}]}
        }
      ]
    }
  end

  def design("bar") do
    %{
      version: 3,
      meta: %{name: "bar"},
      sources: %{categories: %{fields: [:cat, :n]}},
      frames: %{
        main: cartesian(%{x: %{kind: :band, domain: :auto, padding: 0.2}, y: y_zero()})
      },
      marks: [%{type: :rect, data: :categories, channels: %{x0: :cat, x1: :cat, y0: 0, y1: :n}}]
    }
  end

  def design("scatter") do
    %{
      version: 3,
      meta: %{name: "scatter"},
      sources: %{points: %{fields: [:host, :x, :y], requires: %{host: [:identity]}}},
      frames: %{
        main:
          cartesian(%{
            x: %{kind: :linear, domain: [0, :auto]},
            y: %{kind: :linear, domain: [0, :auto]}
          })
      },
      marks: [%{type: :symbol, data: :points, channels: %{x: :x, y: :y}}]
    }
  end

  def design("polar") do
    %{
      version: 3,
      meta: %{name: "polar"},
      sources: %{shares: %{fields: [:k, :n]}},
      frames: %{
        main: %{
          kind: :polar,
          margin: %{top: 10, right: 10, bottom: 10, left: 10},
          scales: %{angle: %{kind: :band, domain: :auto}, r: %{kind: :linear, domain: [0, :auto]}}
        }
      },
      marks: [%{type: :rose, data: :shares, channels: %{angle: :k, value: :n}}]
    }
  end

  def design("geographic") do
    %{
      version: 3,
      meta: %{name: "geographic"},
      sources: %{sites: %{fields: [:lon, :lat]}},
      frames: %{main: %{kind: :geo, projection: %{type: :mercator}}},
      marks: [%{type: :circle, data: :sites, channels: %{x: :lon, y: :lat}}]
    }
  end

  def design("facet") do
    %{
      version: 3,
      meta: %{name: "facet"},
      sources: %{series: %{fields: [:t, :v, :g]}},
      frames: %{
        main: %{
          kind: :facet,
          facet: %{by: :g},
          scales: %{x: %{kind: :time}, y: y_zero()}
        }
      },
      marks: [%{type: :line, data: :series, channels: %{x: :t, y: :v}}]
    }
  end

  # -- drawing both sides ---------------------------------------------------------------------

  @doc "The Frame's context for a pair at the still size, in `mode`."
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

  @doc "The Frame of a pair, initialized and given its deliveries."
  @spec frame(map(), atom()) :: Value.t()
  def frame(%{fixture: fixture} = pair, mode \\ :socketless) do
    fixture.deliveries
    |> Enum.sort()
    |> Enum.reduce(Macaw.Frame.init(fixture.settings, context(pair, mode)), fn {s, d}, v ->
      Value.delivery(v, s, d)
    end)
  end

  @doc """
  visualize's sources for a pair: the fixture's rows by slot, each delivery naming its
  slot's schema version, as visualize reads a source's schema from its delivery.
  """
  @spec sources(map()) :: map()
  def sources(%{fixture: fixture}) do
    Map.new(fixture.deliveries, fn {slot, %Delivery{} = d} ->
      {:ok, rows} = Delivery.rows(d)
      schema = Map.fetch!(fixture.schemas, slot)
      {String.to_atom(slot), Delivery.new!(rows, schema: Macaw.Data.Schema.version(schema))}
    end)
  end

  @doc "visualize's chart of a pair, applied to its sources at the still size."
  @spec applied(map()) :: term()
  def applied(%{design: design} = pair) do
    {:ok, applied} =
      Visualize.Chart.apply(design, sources: sources(pair), schemas: schemas(pair), size: @size)

    applied
  end

  @doc "visualize's schemas for a pair: the fixture's, by slot."
  @spec schemas(map()) :: Macaw.Data.Schema.Cache.t()
  def schemas(%{fixture: fixture}),
    do:
      Macaw.Data.Schema.Cache.new(
        for {s, schema} <- fixture.schemas, do: {String.to_atom(s), schema}
      )

  @doc "The Frame's still picture of a pair as a standalone SVG, colors literal."
  @spec frame_svg(map()) :: String.t()
  def frame_svg(pair), do: pair |> frame() |> then(& &1.drawing.svg) |> standalone()

  @doc "visualize's still picture of a pair as a standalone SVG, colors literal."
  @spec visualize_svg(map()) :: String.t()
  def visualize_svg(pair),
    do: pair |> applied() |> Visualize.Chart.render(resolve: :literal) |> standalone()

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
