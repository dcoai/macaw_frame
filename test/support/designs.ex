defmodule Macaw.Frame.Test.Designs do
  @moduledoc """
  The fixture designs the frame document's tests read (spec/14 §1): visualize's thirteen
  test designs (`test/support/designs/*.exs`), written in the frame document's shape:
  `slots` for `sources`, `layers` naming kinds by string for `marks`, steps naming their
  operation for transforms, styles in their parts, names as strings and no `version`.
  """

  alias Macaw.Layers.Var

  @x_time %{kind: :time}
  @y_zero %{kind: :linear, domain: [0, :auto], nice: true}
  @margin %{top: 20, right: 20, bottom: 30, left: 40}

  @doc "Every fixture design, `{name, design}`, by name."
  @spec all() :: [{String.t(), map()}]
  def all do
    [
      {"area", area()},
      {"bar", bar()},
      {"heatmap", heatmap()},
      {"histogram", histogram()},
      {"line", line()},
      {"rose", rose()},
      {"scatter", scatter()},
      {"single_stat", single_stat()},
      {"stacked_area", stacked_area()},
      {"stacked_bar", stacked_bar()},
      {"state_timeline", state_timeline()},
      {"status_strip", status_strip()},
      {"step", step()}
    ]
  end

  @doc "One fixture by name."
  @spec design(String.t()) :: map()
  def design(name), do: all() |> List.keyfind(name, 0) |> elem(1)

  defp cartesian(scales, axes, extra \\ %{}),
    do: Map.merge(%{kind: "cartesian", margin: @margin, scales: scales, axes: axes}, extra)

  defp title(text), do: %{anchor: :title, text: text}

  defp solid(color), do: %{type: :solid, color: color}

  defp area do
    %{
      meta: %{name: "area"},
      slots: %{"series" => %{fields: ["t", "v"]}},
      styles: %{
        "series" => %{fill: %{opacity: 0.4}, stroke: %{type: :solid, color: {:series, 1}}}
      },
      frames: %{
        "main" =>
          cartesian(%{"x" => @x_time, "y" => @y_zero}, [
            %{scale: "x", side: :bottom, ticks: 4, format: "%H:%M"},
            %{scale: "y", side: :left, ticks: 4}
          ])
      },
      layers: [
        %{kind: "area", data: "series", channels: %{"x" => "t", "y" => "v"}, style: "series"}
      ],
      labels: [title("Area")]
    }
  end

  defp bar do
    %{
      meta: %{name: "bar"},
      slots: %{"categories" => %{fields: ["cat", "n"]}},
      frames: %{
        "main" =>
          cartesian(%{"x" => %{kind: :band, domain: :auto, padding: 0.2}, "y" => @y_zero}, [
            %{scale: "x", side: :bottom},
            %{scale: "y", side: :left, ticks: 4, grid: true}
          ])
      },
      layers: [
        %{
          kind: "rect",
          data: "categories",
          channels: %{"x0" => "cat", "x1" => "cat", "y0" => 0, "y1" => "n"},
          label: %{text: "\#{field(n)}", anchor: :top}
        }
      ],
      labels: [title("Bar")]
    }
  end

  defp heatmap do
    %{
      meta: %{name: "heatmap"},
      slots: %{"heat" => %{fields: ["hour", "day", "v"]}},
      frames: %{
        "main" =>
          cartesian(
            %{
              "x" => %{kind: :band, padding: 0.05},
              "y" => %{kind: :band, padding: 0.05},
              "color" => %{kind: :sequential, domain: [0, :auto]}
            },
            [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
            %{legend: %{scale: "color", position: :top_right}}
          )
      },
      layers: [
        %{
          kind: "rect",
          data: "heat",
          channels: %{
            "x0" => "hour",
            "x1" => "hour",
            "y0" => "day",
            "y1" => "day",
            "value" => "v"
          }
        }
      ],
      labels: [title("Heatmap")]
    }
  end

  defp histogram do
    %{
      meta: %{name: "histogram"},
      slots: %{"samples" => %{fields: ["w"]}},
      vars: %{"bins" => %{type: :number, default: 5}},
      frames: %{
        "main" =>
          cartesian(%{"x" => %{kind: :linear}, "y" => %{kind: :linear, domain: [0, :auto]}}, [
            %{scale: "x", side: :bottom, ticks: 5},
            %{scale: "y", side: :left, ticks: 4, grid: true}
          ])
      },
      layers: [
        %{
          kind: "rect",
          data: %{
            slot: "samples",
            steps: [%{"op" => "bin", "field" => "w", "thresholds" => Var.new("bins")}]
          },
          channels: %{"x0" => "x0", "x1" => "x1", "y0" => "y0", "y1" => "count"}
        }
      ],
      labels: [title("Histogram"), %{anchor: {:axis, "x"}, text: "kg"}]
    }
  end

  defp line do
    %{
      meta: %{name: "line"},
      slots: %{"primary" => %{fields: ["t", "v"]}, "events" => %{fields: ["at", "sha"]}},
      vars: %{
        "title" => %{type: :text, default: "Weight"},
        "unit" => %{type: :text, default: "kg"}
      },
      styles: %{
        "series" => %{stroke: %{width: 1.5}},
        "muted" => %{stroke: solid({:color, "axis"}), opacity: 0.6}
      },
      frames: %{
        "main" =>
          cartesian(%{"x" => @x_time, "y" => @y_zero}, [
            %{scale: "x", side: :bottom, ticks: 4, format: "%H:%M"},
            %{scale: "y", side: :left, ticks: 4, grid: true}
          ])
      },
      layers: [
        %{kind: "line", data: "primary", channels: %{"x" => "t", "y" => "v"}, style: "series"},
        %{
          kind: "rule",
          data: "events",
          channels: %{"x" => "at"},
          label: %{text: "deploy \#{field(sha)}"},
          style: "muted"
        }
      ],
      labels: [
        %{anchor: :title, text: "\#{var(title)}"},
        %{anchor: {:axis, "y"}, text: "\#{var(unit)}"}
      ]
    }
  end

  defp rose do
    %{
      meta: %{name: "rose"},
      slots: %{"wind" => %{fields: ["bearing", "count"]}},
      styles: %{"petal" => %{fill: solid({:series, 1}), stroke: solid({:color, "background"})}},
      frames: %{
        "main" => %{
          kind: "polar",
          margin: %{top: 30, right: 30, bottom: 30, left: 30},
          scales: %{
            "angle" => %{kind: :radial, domain: [0, 360]},
            "r" => %{kind: :sqrt, domain: [0, :auto]}
          },
          axes: [
            %{scale: "angle", side: :bottom, ticks: 8, grid: true},
            %{scale: "r", side: :top, ticks: 3, grid: true}
          ]
        }
      },
      layers: [
        %{
          kind: "rose",
          data: "wind",
          channels: %{"angle" => "bearing", "value" => "count"},
          options: %{"width" => 45, "pad_angle" => 0.02},
          style: "petal"
        }
      ],
      labels: [title("Wind")]
    }
  end

  defp scatter do
    %{
      meta: %{name: "scatter"},
      slots: %{"samples" => %{fields: ["w", "s"]}},
      styles: %{"dot" => %{marker: %{shape: :circle, size: 40}, fill: %{opacity: 0.7}}},
      frames: %{
        "main" =>
          cartesian(%{"x" => %{kind: :linear, nice: true}, "y" => %{kind: :linear, nice: true}}, [
            %{scale: "x", side: :bottom, ticks: 5, grid: true},
            %{scale: "y", side: :left, ticks: 4, grid: true}
          ])
      },
      layers: [
        %{kind: "symbol", data: "samples", channels: %{"x" => "w", "y" => "s"}, style: "dot"}
      ],
      labels: [
        title("Weight against sleep"),
        %{anchor: {:axis, "x"}, text: "kg"},
        %{anchor: {:axis, "y"}, text: "h"}
      ]
    }
  end

  defp single_stat do
    %{
      meta: %{name: "single_stat"},
      slots: %{"series" => %{fields: ["t", "v"]}},
      vars: %{
        "value" => %{type: :text, default: "8 kg"},
        "delta" => %{type: :text, default: "+1.5 vs last week"}
      },
      styles: %{
        "spark" => %{stroke: %{type: :solid, color: {:series, 1}, width: 1}},
        "big" => %{fill: solid({:color, "text"}), font: %{size: :title_size, weight: :bold}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: 40, right: 10, bottom: 10, left: 10},
          scales: %{"x" => @x_time, "y" => %{kind: :linear, domain: [0, :auto]}}
        }
      },
      layers: [
        %{kind: "line", data: "series", channels: %{"x" => "t", "y" => "v"}, style: "spark"}
      ],
      labels: [
        %{anchor: {:frame, :top_left}, text: "\#{var(value)}", style: "big", dy: -30},
        %{anchor: {:frame, :top_right}, text: "\#{var(delta)}", dy: -30}
      ]
    }
  end

  defp stacked_area do
    %{
      meta: %{name: "stacked_area"},
      slots: %{"series" => %{fields: ["t", "a", "b", "c"]}},
      frames: %{
        "main" =>
          cartesian(
            %{"x" => @x_time, "y" => @y_zero, "color" => %{kind: :ordinal}},
            [
              %{scale: "x", side: :bottom, ticks: 4, format: "%H:%M"},
              %{scale: "y", side: :left, ticks: 4}
            ],
            %{legend: %{scale: "color", position: :top_left}}
          )
      },
      layers: [
        %{
          kind: "area",
          data: %{slot: "series", steps: [%{"op" => "stack", "fields" => ["a", "b", "c"]}]},
          channels: %{"x" => "t", "y" => "y1", "y0" => "y0", "series" => "key"}
        }
      ],
      labels: [title("Stacked area")]
    }
  end

  defp stacked_bar do
    %{
      meta: %{name: "stacked_bar"},
      slots: %{"categories" => %{fields: ["cat", "a", "b", "c"]}},
      frames: %{
        "main" =>
          cartesian(
            %{"x" => %{kind: :band, padding: 0.2}, "y" => @y_zero, "color" => %{kind: :ordinal}},
            [%{scale: "x", side: :bottom}, %{scale: "y", side: :left, ticks: 4, grid: true}],
            %{legend: %{scale: "color", position: :top_right}}
          )
      },
      layers: [
        %{
          kind: "rect",
          data: %{slot: "categories", steps: [%{"op" => "stack", "fields" => ["a", "b", "c"]}]},
          channels: %{"x0" => "cat", "x1" => "cat", "y0" => "y0", "y1" => "y1", "value" => "key"}
        }
      ],
      labels: [title("Stacked bar")]
    }
  end

  defp state_timeline do
    %{
      meta: %{name: "state_timeline"},
      slots: %{"states" => %{fields: ["t0", "t1", "state"]}},
      vars: %{"band" => %{type: :term, default: %{"height" => 50}}},
      styles: %{
        "by_state" => %{fill: solid({:field, "state"}), stroke: solid({:color, "background"})},
        "over" => %{
          fill: solid({:color, "background"}),
          font: %{size: :font_size, family: :font_family}
        }
      },
      frames: %{
        "main" =>
          cartesian(
            %{"x" => @x_time, "color" => %{kind: :ordinal, domain: ["ok", "degraded", "down"]}},
            [%{scale: "x", side: :bottom, ticks: 6, format: "%H:%M"}],
            %{legend: %{scale: "color", position: :top}}
          )
      },
      layers: [
        %{
          kind: "band",
          data: "states",
          channels: %{"x0" => "t0", "x1" => "t1"},
          options: Var.new("band"),
          style: "by_state",
          label: %{text: "\#{field(state)}", anchor: :middle, style: "over"}
        }
      ],
      labels: [title("Build status")]
    }
  end

  defp status_strip do
    %{
      meta: %{name: "status_strip"},
      slots: %{"flags" => %{fields: ["t0", "t1", "ok"]}},
      styles: %{"flag" => %{fill: solid({:field, "ok"})}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: 10, right: 10, bottom: 30, left: 10},
          scales: %{
            "x" => @x_time,
            "color" => %{
              kind: :ordinal,
              domain: ["pass", "fail"],
              range: [{:color, "good"}, {:color, "bad"}]
            }
          },
          axes: [%{scale: "x", side: :bottom, ticks: 6, format: "%H:%M"}]
        }
      },
      layers: [
        %{
          kind: "band",
          data: "flags",
          channels: %{"x0" => "t0", "x1" => "t1"},
          options: %{"height" => 20},
          style: "flag"
        }
      ]
    }
  end

  defp step do
    %{
      meta: %{name: "step"},
      slots: %{"series" => %{fields: ["t", "mood"]}},
      styles: %{"series" => %{stroke: %{width: 1.5}, curve: %{type: :step_after}}},
      frames: %{
        "main" =>
          cartesian(%{"x" => @x_time, "y" => %{kind: :band, domain: ["down", "base", "up"]}}, [
            %{scale: "x", side: :bottom, ticks: 4, format: "%H:%M"},
            %{scale: "y", side: :left, grid: true}
          ])
      },
      layers: [
        %{kind: "line", data: "series", channels: %{"x" => "t", "y" => "mood"}, style: "series"}
      ],
      labels: [title("Mood")]
    }
  end
end
