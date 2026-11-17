defmodule Macaw.Frame.Test.LayerFixtures do
  @moduledoc """
  The first cut's layer kinds' fixture sets (spec/04 §3): one fixture per distinct shape of
  a kind's declarations and at least one per model it draws in, each with its SVG goldens
  under `test/support/golden/layers/<kind>/`.
  """

  @cartesian %{
    kind: "cartesian",
    margin: %{top: 10, right: 10, bottom: 10, left: 10},
    scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  @polar %{
    kind: "polar",
    margin: %{top: 10, right: 10, bottom: 10, left: 10},
    scales: %{
      "angle" => %{kind: :band, domain: ["a", "b", "c", "d"]},
      "r" => %{kind: :linear, domain: [0, 10]}
    }
  }

  @polar_linear %{
    kind: "polar",
    margin: %{top: 10, right: 10, bottom: 10, left: 10},
    scales: %{
      "angle" => %{kind: :linear, domain: [0, 10]},
      "r" => %{kind: :linear, domain: [0, 10]}
    }
  }

  @series [
    %{"t" => 0, "v" => 2, "lo" => 1, "hi" => 3, "olo" => 0, "ohi" => 4, "s" => "a"},
    %{"t" => 2, "v" => 4, "lo" => 3, "hi" => 5, "olo" => 2, "ohi" => 6, "s" => "a"},
    %{"t" => 4, "v" => nil, "lo" => 4, "hi" => 6, "olo" => 3, "ohi" => 7, "s" => "a"},
    %{"t" => 6, "v" => 5, "lo" => 4, "hi" => 6, "olo" => 3, "ohi" => 7, "s" => "a"},
    %{"t" => 8, "v" => 7, "lo" => 6, "hi" => 8, "olo" => 5, "ohi" => 9, "s" => "a"},
    %{"t" => 1, "v" => 6, "lo" => 5, "hi" => 7, "olo" => 4, "ohi" => 8, "s" => "b"},
    %{"t" => 5, "v" => 3, "lo" => 2, "hi" => 4, "olo" => 1, "ohi" => 5, "s" => "b"},
    %{"t" => 9, "v" => 8, "lo" => 7, "hi" => 9, "olo" => 6, "ohi" => 10, "s" => "b"}
  ]

  @categories [
    %{"c" => "a", "v" => 3, "s" => "p"},
    %{"c" => "b", "v" => 6, "s" => "p"},
    %{"c" => "c", "v" => 4, "s" => "q"},
    %{"c" => "d", "v" => 8, "s" => "q"}
  ]

  @spans [
    %{"x0" => 1, "x1" => 3, "y" => "up", "s" => "ok"},
    %{"x0" => 3, "x1" => 7, "y" => "up", "s" => "bad"},
    %{"x0" => 6, "x1" => 12, "y" => "down", "s" => "ok"},
    %{"x0" => -4, "x1" => -1, "y" => "down", "s" => "ok"}
  ]

  defp fixture(name, layer, model, rows, size \\ {200, 120}),
    do: %{name: name, layer: layer, model: model, rows: rows, schema: nil, size: size}

  @doc "A kind's fixture set, by its name."
  @spec of(String.t()) :: [map()]
  def of("line") do
    [
      fixture(
        "series",
        %{kind: "line", channels: %{"x" => "t", "y" => "v", "series" => "s"}},
        @cartesian,
        @series
      ),
      fixture(
        "labeled",
        %{
          kind: "line",
          channels: %{"x" => "t", "y" => "v", "series" => "s"},
          style: %{curve: :monotone_x},
          label: %{text: "\#{field(s)}", anchor: :right}
        },
        @cartesian,
        @series
      ),
      fixture("radar", %{kind: "line", channels: %{"x" => "c", "y" => "v"}}, @polar, @categories)
    ]
  end

  def of("area") do
    [
      fixture(
        "series",
        %{kind: "area", channels: %{"x" => "t", "y" => "v", "series" => "s"}},
        @cartesian,
        @series
      ),
      fixture(
        "bounds",
        %{kind: "area", channels: %{"x" => "t", "y" => "hi", "y0" => "lo"}},
        @cartesian,
        @series
      ),
      fixture("radar", %{kind: "area", channels: %{"x" => "c", "y" => "v"}}, @polar, @categories)
    ]
  end

  def of("band") do
    y = put_in(@cartesian, [:scales, "y"], %{kind: :band, domain: ["up", "down"]})

    [
      fixture(
        "timeline",
        %{kind: "band", channels: %{"x0" => "x0", "x1" => "x1", "y" => "y", "series" => "s"}},
        y,
        @spans
      ),
      fixture(
        "labeled",
        %{
          kind: "band",
          channels: %{"x0" => "x0", "x1" => "x1"},
          label: %{text: "\#{field(s)}", anchor: :middle, fit: :hide}
        },
        @cartesian,
        @spans
      ),
      fixture(
        "sectors",
        %{kind: "band", channels: %{"x0" => "x0", "x1" => "x1", "y" => 5}},
        @polar_linear,
        @spans
      )
    ]
  end

  def of("x_band") do
    [
      fixture(
        "spans",
        %{kind: "x_band", channels: %{"x0" => "x0", "x1" => "x1", "series" => "s"}},
        @cartesian,
        @spans
      ),
      fixture(
        "labeled",
        %{
          kind: "x_band",
          channels: %{"x0" => "x0", "x1" => "x1"},
          label: %{text: "\#{field(s)}"}
        },
        @cartesian,
        @spans
      ),
      fixture(
        "wedges",
        %{kind: "x_band", channels: %{"x0" => "x0", "x1" => "x1"}},
        @polar_linear,
        @spans
      )
    ]
  end

  def of("rule") do
    [
      fixture(
        "down",
        %{kind: "rule", channels: %{"x" => "t", "series" => "s"}},
        @cartesian,
        @series
      ),
      fixture(
        "across",
        %{kind: "rule", channels: %{"y" => "v"}, label: %{text: "v=\#{field(v)}"}},
        @cartesian,
        @series
      ),
      fixture("spokes", %{kind: "rule", channels: %{"x" => "t"}}, @polar_linear, @series),
      fixture("rings", %{kind: "rule", channels: %{"y" => "v"}}, @polar_linear, @series)
    ]
  end

  def of("percentile_band") do
    channels = %{"x" => "t", "median" => "v", "inner_lo" => "lo", "inner_hi" => "hi"}

    [
      fixture(
        "bands",
        %{
          kind: "percentile_band",
          channels: Map.merge(channels, %{"outer_lo" => "olo", "outer_hi" => "ohi"})
        },
        @cartesian,
        Enum.filter(@series, &(&1["s"] == "a"))
      ),
      fixture("inner", %{kind: "percentile_band", channels: channels}, @cartesian, @series),
      fixture("polar", %{kind: "percentile_band", channels: channels}, @polar_linear, @series)
    ]
  end

  @geographic %{kind: "geographic", projection: %{type: "mercator"}}

  @points [
    %{"t" => 1, "v" => 2, "z" => 40, "s" => "a", "w" => "low"},
    %{"t" => 3, "v" => 7, "z" => 90, "s" => "a", "w" => "high"},
    %{"t" => 5, "v" => 4, "z" => 20, "s" => "b", "w" => "low"},
    %{"t" => 8, "v" => 9, "z" => 60, "s" => nil, "w" => "odd"}
  ]

  @pixels [
    %{"x" => 20, "y" => 30, "s" => "a"},
    %{"x" => 80, "y" => 60, "s" => "b"},
    %{"x" => nil, "y" => 10, "s" => "a"}
  ]

  @shares [
    %{"k" => "a", "v" => 3, "a0" => 0.0, "a1" => 1.5, "s" => "a"},
    %{"k" => "b", "v" => 5, "a0" => 1.5, "a1" => 4.0, "s" => "b"},
    %{"k" => "c", "v" => 2, "a0" => 4.0, "a1" => 6.0, "s" => "c"}
  ]

  def of("symbol") do
    [
      fixture(
        "scatter",
        %{kind: "symbol", channels: %{"x" => "t", "y" => "v", "series" => "s"}},
        @cartesian,
        @points
      ),
      fixture(
        "bubbles",
        %{
          kind: "symbol",
          channels: %{"x" => "t", "y" => "v", "value" => "z"},
          style: %{marker: %{shape: :diamond}},
          label: %{text: "\#{field(w)}", anchor: :right}
        },
        @cartesian,
        @points
      ),
      fixture(
        "polar",
        %{kind: "symbol", channels: %{"x" => "c", "y" => "v"}},
        @polar,
        @categories
      ),
      fixture(
        "projected",
        %{kind: "symbol", channels: %{"x" => "x", "y" => "y"}},
        @geographic,
        @pixels
      )
    ]
  end

  def of("circle") do
    [
      fixture(
        "scatter",
        %{kind: "circle", channels: %{"x" => "t", "y" => "v", "series" => "s"}},
        @cartesian,
        @points
      ),
      fixture(
        "sized",
        %{
          kind: "circle",
          channels: %{"x" => "t", "y" => "v", "value" => "v"},
          label: %{text: "\#{field(w)}", anchor: :middle, fit: :truncate}
        },
        @cartesian,
        @points
      ),
      fixture(
        "polar",
        %{kind: "circle", channels: %{"x" => "c", "y" => "v"}},
        @polar,
        @categories
      ),
      fixture(
        "projected",
        %{kind: "circle", channels: %{"x" => "x", "y" => "y"}},
        @geographic,
        @pixels
      )
    ]
  end

  def of("needle") do
    gauge = %{
      kind: "polar",
      margin: %{top: 10, right: 10, bottom: 10, left: 10},
      scales: %{
        "angle" => %{kind: :linear, domain: [0, 100]},
        "r" => %{kind: :linear, domain: [0, 10]}
      }
    }

    [
      fixture("gauge", %{kind: "needle", channels: %{"x" => "v"}}, gauge, [
        %{"v" => 30},
        %{"v" => 75}
      ]),
      fixture(
        "labeled",
        %{
          kind: "needle",
          channels: %{"x" => "v", "y" => "r"},
          options: %{"cap" => :round, "width" => 8},
          label: %{text: "\#{field(v)}"}
        },
        gauge,
        [%{"v" => 60, "r" => 8}]
      )
    ]
  end

  def of("arc") do
    [
      fixture(
        "pie",
        %{kind: "arc", channels: %{"value" => "v", "series" => "s"}},
        @cartesian,
        @shares
      ),
      fixture(
        "donut",
        %{
          kind: "arc",
          channels: %{"value" => "v"},
          options: %{"inner_radius" => 20, "pad_angle" => 0.02},
          label: %{text: "\#{field(k)}", anchor: :middle}
        },
        @cartesian,
        @shares
      ),
      fixture(
        "angled",
        %{kind: "arc", channels: %{"start" => "a0", "end" => "a1", "series" => "s"}},
        @polar_linear,
        @shares
      )
    ]
  end

  def of("rose") do
    rose = put_in(@polar, [:scales, "angle"], %{kind: :band, domain: ["a", "b", "c"]})

    [
      fixture(
        "rose",
        %{kind: "rose", channels: %{"angle" => "k", "value" => "v", "series" => "s"}},
        rose,
        @shares
      ),
      fixture("cartesian", %{kind: "rose", channels: %{"angle" => "k"}}, @cartesian, @shares)
    ]
  end

  def of("rect") do
    bars = put_in(@cartesian, [:scales, "x"], %{kind: :band, domain: ["a", "b", "c", "d"]})

    [
      fixture(
        "bars",
        %{
          kind: "rect",
          channels: %{"x0" => "c", "x1" => "c", "y0" => 0, "y1" => "v", "series" => "s"}
        },
        bars,
        @categories
      ),
      fixture(
        "labeled",
        %{
          kind: "rect",
          channels: %{"x0" => "c", "x1" => "c", "y0" => 0, "y1" => "v"},
          options: %{"corner_radius" => 2},
          label: %{text: "\#{field(v)}", anchor: :y1}
        },
        bars,
        @categories
      ),
      fixture(
        "radial",
        %{kind: "rect", channels: %{"x0" => "t", "x1" => "v", "y0" => 2, "y1" => 5}},
        @polar_linear,
        @points
      )
    ]
  end

  def of("path") do
    square =
      Macaw.Draw.IR.Path.from_commands([
        {:M, 10, 10},
        {:L, 60, 10},
        {:L, 60, 60},
        {:L, 10, 60},
        :Z
      ])

    link = Macaw.Draw.IR.Path.from_commands([{:M, 70, 20}, {:C, 90, 20, 90, 80, 110, 80}])
    rows = [%{"p" => square, "s" => "a"}, %{"p" => link, "s" => "b"}, %{"p" => nil, "s" => "a"}]

    [
      fixture(
        "paths",
        %{kind: "path", channels: %{"path" => "p", "series" => "s"}},
        @cartesian,
        rows
      ),
      fixture(
        "links",
        %{
          kind: "path",
          channels: %{"path" => "p"},
          style: %{fill: :none, stroke: %{color: {:color, "axis"}}}
        },
        @cartesian,
        rows
      ),
      fixture("regions", %{kind: "path", channels: %{"path" => "p"}}, @geographic, rows)
    ]
  end

  def of("text") do
    [
      fixture(
        "values",
        %{kind: "text", channels: %{"x" => "t", "y" => "v", "value" => "w", "series" => "s"}},
        @cartesian,
        @points
      ),
      fixture(
        "labels",
        %{
          kind: "text",
          channels: %{"x" => "t", "y" => "v"},
          label: %{text: "\#{field(w)}!", anchor: :start},
          style: %{stroke: %{color: {:color, "background"}, width: 2}}
        },
        @cartesian,
        @points
      ),
      fixture(
        "polar",
        %{kind: "text", channels: %{"x" => "c", "y" => "v", "value" => "c"}},
        @polar,
        @categories
      )
    ]
  end

  def of("choose") do
    cases = %{
      "low" => %{kind: "circle", options: %{"radius" => 4}},
      "high" => %{kind: "symbol", style: %{marker: %{shape: :star}}}
    }

    [
      fixture(
        "cases",
        %{kind: "choose", channels: %{"x" => "t", "y" => "v"}, on: "w", cases: cases},
        @cartesian,
        @points
      ),
      fixture(
        "else",
        %{
          kind: "choose",
          channels: %{"x" => "t", "y" => "v", "series" => "s"},
          on: "w",
          cases: cases,
          else: %{kind: "text", channels: %{"value" => "w"}}
        },
        @cartesian,
        @points
      ),
      fixture(
        "polar",
        %{
          kind: "choose",
          channels: %{"x" => "c", "y" => "v"},
          on: "s",
          cases: %{
            "p" => %{kind: "rect", channels: %{"x0" => "c", "x1" => "c", "y0" => 0, "y1" => "v"}}
          }
        },
        @polar,
        @categories
      )
    ]
  end

  def of("tiles") do
    {:ok, url} =
      Macaw.Layers.Url.new("https://{s}.tile.example/{z}/{x}/{y}.png",
        subdomains: ["a", "b", "c"]
      )

    tiles = %{url: url, attribution: "© Example"}

    [
      %{
        fixture("basemap", %{kind: "tiles", tiles: tiles}, @geographic, [], {256, 256})
        | rows: []
      },
      %{
        fixture(
          "styled",
          %{kind: "tiles", tiles: Map.put(tiles, :max_zoom, 3), style: %{opacity: 0.8}},
          @geographic,
          [],
          {300, 200}
        )
        | rows: []
      }
    ]
  end

  # The second cut's kinds (spec/04 §5.1, §5.3) keep their fixtures beside these.
  def of(name) when name in ~w(node edge lane grid), do: Macaw.Frame.Test.DiagramFixtures.of(name)
  def of(name), do: Macaw.Frame.Test.SecondCutFixtures.of(name)
end
