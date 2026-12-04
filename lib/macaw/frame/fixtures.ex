defmodule Macaw.Frame.Fixtures do
  @moduledoc """
  The fixture sets the components run macaw_component's kit over (spec/01 §10;
  macaw_component spec/04 §3): one fixture for each distinct declaration shape of the
  Frame — a layer kind, a coordinate model, a backend, an interaction set and a bound
  parameter — each with its deliveries, its resolved bindings and its schemas, and a
  pair with equal settings and different deliveries for the kit's `:token` check.

  Each fixture is a map of the kit's keys (`name`, `settings`, `deliveries`, `bindings`,
  `schemas`, `events`): `frame/0` is the Frame's set, and `fixture/1` one of it by name;
  `sparkline/0` is the Sparkline's (spec/01 §6): one per kind, `x` type and mark, a
  design with its furniture to strip, and the `:token` pair; `legend/0` the shared
  Legend's (spec/01 §7): declared values, one hidden, and a derived source twice.
  Each delivery is built in place from rows (a static source standing in until a captured
  one lands, macaw_data#308). It names no schema version: the kit's `:bindings` check
  renames a slot's schema and keeps the delivery's version, which would read as another
  version of the schema (§3.3); the version check is the Frame's own tests'.

      iex> Enum.map(Macaw.Frame.Fixtures.frame(), & &1.name) |> Enum.take(2)
      ["line", "line other data"]
  """

  alias Macaw.Data.{Delivery, Schema}

  @t0 ~U[2026-01-01 00:00:00Z]

  @margin %{top: 20, right: 20, bottom: 30, left: 40}

  @doc "The Frame's fixture set, in order."
  @spec frame() :: [map(), ...]
  def frame do
    [
      line(),
      line_other(),
      two_slots(),
      area(),
      bar(),
      scatter(),
      brush(),
      synced(),
      canvas(),
      variable(),
      polar(),
      geographic(),
      facet(),
      adopted()
    ]
  end

  @doc "The Sparkline's fixture set, in order (spec/01 §6)."
  @spec sparkline() :: [map(), ...]
  def sparkline do
    readings = for i <- 0..30, do: 20 + 8 * :math.sin(i / 4)

    [
      spark("spark line", %{}, readings),
      spark("spark line other data", %{}, Enum.map(readings, &(&1 * 2))),
      spark("spark area", %{"kind" => "area"}, readings),
      spark("spark bar", %{"kind" => "bar", "mark" => "none"}, Enum.take(readings, 12)),
      spark("spark extremes", %{"mark" => "extremes", "label" => "Latency"}, readings),
      spark_number(),
      spark_design()
    ]
  end

  @doc """
  The shared Legend's fixture set, in order (spec/01 §7): a field whose schema declares
  its values, names and colors, the same with one value hidden, and a derived source of
  one row per entry, twice with equal settings and other rows for the `:token` check.
  """
  @spec legend() :: [map(), ...]
  def legend do
    states =
      for {state, i} <- Enum.with_index(~w(ok warn down idle ok)), do: %{"s" => state, "n" => i}

    declared = %{
      "s" => %{
        type: :category,
        label: "State",
        values: [
          %{value: "ok", name: "Healthy"},
          %{value: "warn", name: "Degraded"},
          "down",
          "idle"
        ]
      },
      "n" => %{type: :number}
    }

    # The page's colors for the states, which the context carries (macaw_component#101):
    # data holds no color, so the field's colors are the page's to declare (#127).
    colors = %{
      "s" => %{"ok" => {:color, "good"}, "warn" => {:color, "warning"}, "down" => {:color, "bad"}}
    }

    rows = [
      %{"key" => "cpu", "name" => "CPU", "paint" => Macaw.Layers.Color.parse!("#1f5fa8")},
      %{"key" => "mem", "name" => "Memory", "paint" => nil},
      %{"key" => "disk", "name" => nil, "paint" => Macaw.Layers.Color.parse!("#ffff66")}
    ]

    derived = %{"key" => %{type: :category}, "name" => %{type: :text}, "paint" => %{type: :term}}
    binding = %{"value" => "key", "label" => "name", "color" => "paint"}

    [
      legend_fixture("legend declared", %{}, declared, states, %{"value" => "s"})
      |> Map.put(:colors, colors),
      legend_fixture("legend hidden", %{"hidden" => "warn"}, declared, states, %{"value" => "s"})
      |> Map.put(:colors, colors),
      legend_fixture("legend rows", %{"label" => "Resource"}, derived, rows, binding),
      legend_fixture(
        "legend rows other data",
        %{"label" => "Resource"},
        derived,
        Enum.take(rows, 2),
        binding
      )
    ]
  end

  @doc """
  The catalog fixtures (spec/14 §1): one per catalog fragment of `Macaw.Frame.Package`
  (spec/13), in the package's order, each its fragment's first fixture placed at a use
  site (`Macaw.Frame.Catalog.place/3`) with the fixture's parameters, its slots' schemas,
  its bindings and a delivery per slot. Each also holds `catalog` (the fragment's id),
  `site` (the use site) and `cost` (`:light`, or `:heavy` for a fixture whose purpose is
  to be expensive, spec/12 §5.3).
  """
  @spec catalog() :: [map()]
  def catalog, do: Enum.map(Macaw.Frame.Package.catalogs(), &catalog_fixture/1)

  @doc """
  The catalog fixtures the component kit runs over (spec/14 §8.2): `catalog/0` and the
  `:token` check's pair, `charts.line`'s fixture again with other data.
  """
  @spec catalog_kit() :: [map()]
  def catalog_kit do
    for fixture <- catalog() ++ [catalog_fixture(Macaw.Frame.Charts.Line, 1)],
        do: Map.take(fixture, [:name, :settings, :deliveries, :bindings, :schemas, :events])
  end

  @doc "The catalog fixtures' names, one per catalog fragment (spec/14 §1)."
  @spec names() :: [String.t()]
  def names, do: Enum.map(catalog(), & &1.name)

  @doc "A catalog fixture by name: `{:ok, fixture}`, or `:error`."
  @spec get(term()) :: {:ok, map()} | :error
  def get(name) when is_binary(name) do
    case Enum.find(catalog(), &(&1.name == name)) do
      nil -> :error
      fixture -> {:ok, fixture}
    end
  end

  def get(_name), do: :error

  @doc "A catalog fragment's fixture as a kit fixture: its fixture at `index` placed."
  @spec catalog_fixture(module(), non_neg_integer()) :: map()
  def catalog_fixture(module, index \\ 0) do
    spec = Enum.at(module.fixtures(), index)
    # A map layer's fixture is a map with the layer stacked into it (spec/13 §6).
    site = Map.get(spec, :site) || %{"ref" => module.id(), "bind" => spec.bind}
    {:ok, store} = Macaw.Frame.Catalog.store([])
    {:ok, design} = Macaw.Frame.Catalog.place(site, store)

    schemas = Map.new(spec.slots, fn {slot, {fields, _rows}} -> {slot, Schema.new!(fields)} end)

    deliveries =
      Map.new(spec.slots, fn {slot, {_fields, rows}} ->
        {:ok, delivery} = Delivery.new(rows)
        {slot, delivery}
      end)

    roles = for {slot, %{requires: requires}} <- module.slots(), into: %{}, do: {slot, requires}

    bindings =
      Map.new(spec.slots, fn {slot, _} ->
        given = Map.get(spec.bindings, slot, %{})

        defaults =
          for {role, req} <- Map.get(roles, slot, %{}),
              not req.optional,
              into: %{},
              do: {role, role}

        {slot, Map.merge(defaults, given)}
      end)

    %{
      name: spec.name,
      catalog: module.id(),
      site: site,
      cost: spec.cost,
      settings: %{"design" => design},
      deliveries: deliveries,
      bindings: bindings,
      schemas: schemas,
      events: Map.get(spec, :events, [])
    }
  end

  @doc "A fixture of `frame/0` by name, or `:error`."
  @spec fixture(String.t()) :: {:ok, map()} | :error
  def fixture(name) when is_binary(name) do
    case Enum.find(frame(), &(&1.name == name)) do
      nil -> :error
      fixture -> {:ok, fixture}
    end
  end

  def fixture(_name), do: :error

  # -- the fixtures -------------------------------------------------------------------------

  defp line, do: series("line", "line", series_rows(fn i -> 20 + 10 * :math.sin(i / 3) end))

  defp line_other,
    do: %{series("line", "line", series_rows(fn i -> 5 + i end)) | name: "line other data"}

  defp area, do: series("area", "area", series_rows(fn i -> 10 + rem(i * 7, 11) end))

  defp series(name, kind, rows) do
    fixture(name,
      design: %{
        meta: %{name: name},
        slots: %{"series" => %{fields: ["t", "v"]}},
        frames: %{"main" => cartesian(%{"x" => %{kind: :time}, "y" => y_zero()})},
        layers: [%{kind: kind, data: "series", channels: %{"x" => "t", "y" => "v"}}],
        labels: [%{anchor: :title, text: "Load"}]
      },
      slots: %{"series" => {%{"t" => %{type: :time}, "v" => %{type: :number}}, rows}}
    )
  end

  defp two_slots do
    fixture("two slots",
      design: %{
        meta: %{name: "two slots"},
        slots: %{"series" => %{fields: ["t", "v"]}, "events" => %{fields: ["at", "sha"]}},
        frames: %{"main" => cartesian(%{"x" => %{kind: :time}, "y" => y_zero()})},
        layers: [
          %{kind: "line", data: "series", channels: %{"x" => "t", "y" => "v"}},
          %{
            kind: "rule",
            data: "events",
            channels: %{"x" => "at"},
            label: %{text: "deploy \#{field(sha)}"}
          }
        ]
      },
      slots: %{
        "series" => {%{"t" => %{type: :time}, "v" => %{type: :number}}, series_rows(&(&1 * 1.5))},
        "events" =>
          {%{"at" => %{type: :time}, "sha" => %{type: :text}},
           [%{"at" => DateTime.add(@t0, 3_000), "sha" => "abc"}]}
      }
    )
  end

  defp bar do
    fixture("bar",
      design: %{
        meta: %{name: "bar"},
        slots: %{"categories" => %{fields: ["cat", "n"]}},
        frames: %{
          "main" =>
            cartesian(%{"x" => %{kind: :band, domain: :auto, padding: 0.2}, "y" => y_zero()})
        },
        layers: [
          %{
            kind: "rect",
            data: "categories",
            channels: %{"x0" => "cat", "x1" => "cat", "y0" => 0, "y1" => "n"}
          }
        ]
      },
      slots: %{
        "categories" =>
          {%{"cat" => %{type: :category}, "n" => %{type: :number}},
           for({c, n} <- [{"a", 3}, {"b", 7}, {"c", 5}], do: %{"cat" => c, "n" => n})}
      }
    )
  end

  defp scatter do
    fixture("scatter",
      design: %{
        meta: %{name: "scatter"},
        slots: %{"points" => %{fields: ["host", "x", "y"], requires: %{"host" => [:identity]}}},
        interaction: %{pick: true},
        frames: %{
          "main" =>
            cartesian(%{
              "x" => %{kind: :linear, domain: [0, :auto]},
              "y" => %{kind: :linear, domain: [0, :auto]}
            })
        },
        layers: [%{kind: "symbol", data: "points", channels: %{"x" => "x", "y" => "y"}}]
      },
      slots: %{
        "points" =>
          {%{
             "host" => %{type: :category, identity: true},
             "x" => %{type: :number},
             "y" => %{type: :number}
           }, for(i <- 1..6, do: %{"host" => "h#{i}", "x" => i, "y" => rem(i * 5, 7)})}
      },
      events: ["pick"]
    )
  end

  defp brush do
    %{
      series("brush", "line", series_rows(&(&1 * 2.0)))
      | name: "brush"
    }
    |> update_design(&Map.put(&1, :interaction, %{brush: :x}))
    |> Map.put(:events, ["brush", "reset"])
  end

  # A focus over its context: the context frame adopts the focus's time x (spec/03 §2.5),
  # so the Frame declares, types and draws through an adopted scale.
  defp adopted do
    fixture("adopted",
      design: %{
        meta: %{name: "adopted"},
        slots: %{"series" => %{fields: ["t", "v"]}},
        frames: %{
          "focus" =>
            Map.put(cartesian(%{"x" => %{kind: :time}, "y" => y_zero()}), :box, [0, 0, 1, 0.7]),
          "context" =>
            Map.put(
              cartesian(%{"x" => {:frame, "focus", "x"}, "y" => y_zero()}),
              :box,
              [0, 0.7, 1, 0.3]
            )
        },
        layers: [
          %{kind: "line", data: "series", frame: "focus", channels: %{"x" => "t", "y" => "v"}},
          %{kind: "area", data: "series", frame: "context", channels: %{"x" => "t", "y" => "v"}}
        ]
      },
      slots: %{
        "series" =>
          {%{"t" => %{type: :time}, "v" => %{type: :number}}, series_rows(&(4 + rem(&1, 5)))}
      }
    )
  end

  defp synced do
    %{series("synced", "line", series_rows(&(&1 * 0.5))) | name: "synced"}
    |> update_in([:settings], &Map.put(&1, "sync", "ops"))
  end

  defp canvas do
    %{series("canvas", "line", series_rows(&(&1 * 3.0))) | name: "canvas"}
    |> update_in([:settings], &Map.put(&1, "backend", "canvas"))
  end

  defp variable do
    %{series("variable", "line", series_rows(&(&1 + 2.0))) | name: "variable"}
    |> update_design(fn design ->
      design
      |> Map.put(:vars, %{"unit" => %{type: :text, default: "ms"}})
      |> Map.put(:labels, [%{anchor: {:axis, "y"}, text: "\#{var(unit)}"}])
    end)
    |> update_in([:settings], &Map.put(&1, "title", "Latency"))
  end

  defp polar do
    fixture("polar",
      design: %{
        meta: %{name: "polar"},
        slots: %{"shares" => %{fields: ["k", "n"]}},
        frames: %{
          "main" => %{
            kind: "polar",
            margin: %{top: 10, right: 10, bottom: 10, left: 10},
            scales: %{
              "angle" => %{kind: :band, domain: :auto},
              "r" => %{kind: :linear, domain: [0, :auto]}
            }
          }
        },
        layers: [%{kind: "rose", data: "shares", channels: %{"angle" => "k", "value" => "n"}}]
      },
      slots: %{
        "shares" =>
          {%{"k" => %{type: :category}, "n" => %{type: :number}},
           for({k, n} <- [{"n", 4}, {"e", 2}, {"s", 6}, {"w", 3}], do: %{"k" => k, "n" => n})}
      }
    )
  end

  defp geographic do
    fixture("geographic",
      design: %{
        meta: %{name: "geographic"},
        slots: %{"sites" => %{fields: ["lon", "lat"]}},
        frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
        layers: [%{kind: "circle", data: "sites", channels: %{"x" => "lon", "y" => "lat"}}]
      },
      slots: %{
        "sites" =>
          {%{"lon" => %{type: :number}, "lat" => %{type: :number}},
           [%{"lon" => -0.1, "lat" => 51.5}, %{"lon" => 2.35, "lat" => 48.86}]}
      }
    )
  end

  defp facet do
    fixture("facet",
      design: %{
        meta: %{name: "facet"},
        slots: %{"series" => %{fields: ["t", "v", "g"]}},
        frames: %{
          "main" => %{
            kind: "facet",
            facet: %{by: "g"},
            scales: %{"x" => %{kind: :time}, "y" => y_zero()}
          }
        },
        layers: [%{kind: "line", data: "series", channels: %{"x" => "t", "y" => "v"}}]
      },
      slots: %{
        "series" =>
          {%{"t" => %{type: :time}, "v" => %{type: :number}, "g" => %{type: :category}},
           for(
             g <- ["a", "b"],
             i <- 0..5,
             do: %{"t" => DateTime.add(@t0, i * 600), "v" => i, "g" => g}
           )}
      }
    )
  end

  # -- the Sparkline's ----------------------------------------------------------------------

  defp spark(name, settings, readings) do
    rows =
      readings
      |> Enum.with_index()
      |> Enum.map(fn {v, i} -> %{"at" => DateTime.add(@t0, i * 60), "p50" => v} end)

    spark_fixture(
      name,
      settings,
      %{
        "at" => %{type: :time},
        "p50" => %{type: :number, unit: "ms", label: "p50"}
      },
      rows,
      %{"x" => "at", "y" => "p50"}
    )
  end

  defp spark_number do
    rows = for i <- 0..15, do: %{"step" => i, "loss" => 1 / (i + 1)}

    spark_fixture(
      "spark number x",
      %{"kind" => "area"},
      %{"step" => %{type: :number}, "loss" => %{type: :number}},
      rows,
      %{"x" => "step", "y" => "loss"}
    )
  end

  defp spark_design do
    %{
      line()
      | name: "spark design",
        settings: %{
          "design" =>
            line().settings["design"]
            |> put_in([:frames, "main", :axes], [
              %{scale: "x", side: :bottom},
              %{scale: "y", side: :left, grid: true}
            ])
            |> Map.put(:labels, [%{anchor: :title, text: "Load"}])
        }
    }
  end

  defp spark_fixture(name, settings, fields, rows, binding) do
    {:ok, delivery} = Delivery.new(rows)

    %{
      name: name,
      settings: settings,
      deliveries: %{"values" => delivery},
      bindings: %{"values" => binding},
      schemas: %{"values" => Schema.new!(fields)},
      events: []
    }
  end

  defp legend_fixture(name, settings, fields, rows, binding) do
    {:ok, delivery} = Delivery.new(rows)

    %{
      name: name,
      settings: settings,
      deliveries: %{"entries" => delivery},
      bindings: %{"entries" => binding},
      schemas: %{"entries" => Schema.new!(fields)},
      events: ["toggle"]
    }
  end

  # -- building ------------------------------------------------------------------------------

  defp cartesian(scales), do: %{kind: "cartesian", margin: @margin, scales: scales}

  defp y_zero, do: %{kind: :linear, domain: [0, :auto], nice: true}

  defp series_rows(fun),
    do: for(i <- 0..20, do: %{"t" => DateTime.add(@t0, i * 600), "v" => fun.(i)})

  defp update_design(fixture, fun), do: update_in(fixture, [:settings, "design"], fun)

  # A fixture of a design and its slots, each slot `{schema fields, rows}`: its binding
  # reads each role by its own name.
  defp fixture(name, opts) do
    design = Keyword.fetch!(opts, :design)
    slots = Keyword.fetch!(opts, :slots)

    schemas = Map.new(slots, fn {slot, {fields, _rows}} -> {slot, Schema.new!(fields)} end)

    deliveries =
      Map.new(slots, fn {slot, {_fields, rows}} ->
        {:ok, delivery} = Delivery.new(rows)

        {slot, delivery}
      end)

    bindings =
      Map.new(design.slots, fn {slot, %{fields: fields}} ->
        {slot, Map.new(fields, &{&1, &1})}
      end)

    %{
      name: name,
      settings: %{"design" => design},
      deliveries: deliveries,
      bindings: bindings,
      schemas: schemas,
      events: Keyword.get(opts, :events, [])
    }
  end
end
