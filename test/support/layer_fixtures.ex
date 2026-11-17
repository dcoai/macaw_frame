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
end
