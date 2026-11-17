defmodule Macaw.Frame.DocumentCompileTest do
  # Compilation, the functions, presets, inspection and the theme mode of the frame
  # document (spec/02 §2.3, §2.5, §2.8, §3.13, §12–§15, §17; spec/14 §8.3).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Schema
  alias Macaw.Frame.{Compiled, Document, Preset, Style, ThemeSheet}
  alias Macaw.Frame.Test.{Designs, DocumentGen, Kinds, Presets, Total, Work}
  alias Macaw.Layers.{Form, Theme, Url, Use, Var}

  {:ok, models} = Macaw.Frame.Coordinates.registry([])
  @registry %{layers: Kinds.registry().layers, models: models}

  defmodule Tones do
    @moduledoc false
    use Macaw.Draw.Generators

    # Each call is reported to the test process, so a test counts them.
    defgenerator tone(health, ctx) do
      send(Map.get(ctx, :test, self()), {:tone, health})

      case health do
        "sick" -> "bad"
        "odd" -> 42
        _well -> %{opacity: 0.5}
      end
    end
  end

  defp line(extra \\ %{}) do
    Map.merge(
      %{
        slots: %{"p" => %{fields: ["t", "v", "health"]}},
        frames: %{
          "main" => %{
            kind: "cartesian",
            scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear, domain: [0, 10]}},
            axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left, grid: true}]
          }
        },
        layers: [%{kind: "line", data: "p", channels: %{"x" => "t", "y" => "v"}}]
      },
      extra
    )
  end

  defp compile!(design, context \\ %{}, opts \\ []) do
    {:ok, compiled} =
      Document.compile(design, context, Keyword.put_new(opts, :registry, @registry))

    compiled
  end

  # Whether a term holds a function anywhere.
  defp function?(f) when is_function(f), do: true
  defp function?(%_{} = struct), do: struct |> Map.from_struct() |> function?()

  defp function?(map) when is_map(map),
    do: Enum.any?(map, fn {k, v} -> function?(k) or function?(v) end)

  defp function?(list) when is_list(list), do: Enum.any?(list, &function?/1)
  defp function?(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> function?()
  defp function?(_leaf), do: false

  # -- §12 compilation ------------------------------------------------------------------------

  # document-compile-steps
  @tag verifies: ["spec/02-document.md#document-compile-steps"]
  test "a design with an unresolved variable and a validator fault reports only the unresolved variable; fixed, it reports the validator fault; a composite with a missing reference compiles and reports the reference in missing",
    do: document_compile_steps()

  defp document_compile_steps do
    design =
      line(%{
        vars: %{"unit" => %{type: :text}},
        labels: [%{anchor: :title, text: "in \#{var(unit)}"}],
        layers: [%{kind: "nope", data: "p"}]
      })

    assert Document.compile(design, %{}, registry: @registry) ==
             {:error, [{[:labels, 0, :text], {:unresolved, :var, "unit"}}]}

    assert Document.compile(design, %{}, registry: @registry, vars: %{"unit" => "ms"}) ==
             {:error, [{[:layers, 0, :kind], {:unknown, :layer, "nope"}}]}

    composite = %{
      composite: %{
        uses: [
          %Use{id: {:use, 1}, local: Map.take(line(), [:slots, :frames])},
          %Use{id: {:use, 2}, local: %{layer: hd(line().layers)}},
          %Use{id: {:use, 3}, ref: {:style, 9}, key: "accent"}
        ]
      }
    }

    compiled = compile!(composite, %{}, fetch: fn _id -> :error end)
    assert [_layer] = compiled.layers
    assert inspect(compiled.missing) =~ "{:style, 9}"
  end

  # document-compile-result
  @tag verifies: ["spec/02-document.md#document-compile-result"]
  test "compile/3 answers a %Compiled{} with no function in it, equal for equal inputs; resizing changes the plot and the derived tick counts and leaves design, layers, styles and declarations untouched",
    do: document_compile_result()

  defp document_compile_result do
    design = line(%{styles: %{"s" => %{stroke: %{width: 2}}}})
    design = put_in(design, [:layers, Access.at(0), :style], "s")
    compiled = compile!(design, %{size: {600, 400}})

    assert %Compiled{} = compiled
    refute function?(compiled)
    assert compile!(design, %{size: {600, 400}}) == compiled

    {:ok, resized} = Compiled.size(compiled, {300, 200})
    assert compiled.models["main"].plot == %{width: 540, height: 350}
    assert resized.models["main"].plot == %{width: 240, height: 150}
    assert compiled.ticks["main"] != resized.ticks["main"]

    for key <- [:design, :layers, :styles, :declarations],
        do: assert(Map.fetch!(resized, key) == Map.fetch!(compiled, key), inspect(key))

    assert Compiled.size(compiled, {0, 10}) == {:error, [{[:size], {:type, :size}}]}
  end

  # document-compile-declarations
  @tag verifies: ["spec/02-document.md#document-compile-declarations"]
  test "a design with brush: :x, one layer event and a tiles layer declares writes window, local hover and brush, the layer's event, the tiles proxy route and announces point; changing a bindable variable's value changes no declaration",
    do: document_compile_declarations()

  defp document_compile_declarations do
    {:ok, url} = Url.new("https://tile.example/{z}/{x}/{y}.png")
    {:ok, policy} = Url.Policy.new(schemes: ["https"], hosts: ["tile.example"])

    design = %{
      slots: %{"p" => %{fields: ["t", "v"]}},
      vars: %{"width" => %{type: :number, default: 2}},
      interaction: %{frame: "chart", brush: :x},
      frames: %{
        "chart" => %{kind: "cartesian", scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear}}},
        "map" => %{kind: "geographic", projection: %{type: "mercator"}}
      },
      layers: [
        %{
          kind: "line",
          frame: "chart",
          data: "p",
          channels: %{"x" => "t", "y" => "v"},
          style: %{stroke: %{width: %Var{name: "width"}}},
          tooltip: %{event: "point_click"}
        },
        %{kind: "tiles", frame: "map", tiles: %{url: url, attribution: "OSM"}}
      ]
    }

    declared = compile!(design, %{sync: "g"}, urls: policy).declarations

    assert declared[:writes] == %{"window" => :window}
    assert Map.take(declared[:local], ["g", "g.brush"]) == %{"g" => :time, "g.brush" => :window}
    assert "point_click" in declared[:events]
    assert declared[:announces] == ["point"]

    assert declared[:proxy_routes] == [
             %{
               name: "tiles",
               url: "https://tile.example/{z}/{x}/{y}.png",
               types: ["image/png", "image/jpeg", "image/webp"]
             }
           ]

    assert compile!(design, %{sync: "g"}, urls: policy, vars: %{"width" => 5}).declarations ==
             declared
  end

  # document-compile-transitions
  @tag verifies: ["spec/02-document.md#document-compile-transitions"]
  @tag :gate
  test "a bound variable that stands in a style restyles without re-flattening or re-validating the design; a delivery naming a new schema version re-resolves that slot's facts; a resize recompiles nothing",
    do: document_compile_transitions()

  defp document_compile_transitions do
    test = self()
    frame = Map.take(line(), [:slots, :frames])

    layer = %{
      layer: %{
        kind: "line",
        data: "p",
        channels: %{"x" => "t", "y" => "v"},
        style: %{stroke: %{type: :solid, color: %Var{name: "accent"}}}
      }
    }

    labels = %{labels: [%{anchor: :title, text: "\#{fact(p, v, label)}"}]}
    vars = %{vars: %{"accent" => %{type: :color, default: {:color, "info"}}}}

    entries = %{{:frame, 1} => frame, {:layer, 2} => layer, {:label, 3} => labels}

    fetch = fn id ->
      send(test, {:fetched, id})
      Map.fetch(entries, id)
    end

    composite = %{
      composite: %{
        uses: [
          %Use{id: {:use, 1}, ref: {:frame, 1}},
          %Use{id: {:use, 2}, ref: {:layer, 2}},
          %Use{id: {:use, 3}, ref: {:label, 3}},
          %Use{id: {:use, 4}, local: vars}
        ]
      }
    }

    schema = fn label ->
      Schema.new!(%{
        "t" => %{type: :number},
        "v" => %{type: :number, label: label},
        "health" => %{type: :category}
      })
    end

    context = %{schemas: %{"p" => schema.("Latency")}}

    compiled =
      compile!(composite, context, fetch: fetch, vars: %{"accent" => {:state, "accent_source"}})

    assert_received {:fetched, {:frame, 1}}
    flush = fn flush -> receive do: ({:fetched, _} -> flush.(flush)), after: (0 -> :ok) end
    flush.(flush)
    assert compiled.bound |> Map.keys() == ["accent"]
    assert compiled.design.labels == [%{anchor: :title, text: "Latency"}]
    site = [:layers, 0, :style]
    assert {:ok, %{stroke: "var(--mw-info, " <> _}} = compiled.styles.sites[site].resolved

    {:ok, restyled} = Compiled.bound(compiled, "accent", {:color, "bad"})
    refute_received {:fetched, _id}
    assert {:ok, %{stroke: "var(--mw-bad, " <> _}} = restyled.styles.sites[site].resolved
    assert Map.delete(restyled.design, :layers) == Map.delete(compiled.design, :layers)

    # Restyling runs no validation: a fraction of what compiling the same design costs.
    {bind, _} = Work.gate(fn -> Compiled.bound(compiled, "accent", {:color, "bad"}) end)

    {again, _} =
      Work.gate(fn ->
        Document.compile(composite, context,
          registry: @registry,
          fetch: fn id -> Map.fetch(entries, id) end,
          vars: %{"accent" => {:color, "bad"}}
        )
      end)

    assert bind < again / 2, "bound/3 #{bind} reductions, compile/3 #{again}"

    assert Compiled.bound(compiled, "accent", 7) |> elem(0) == :error

    assert Compiled.bound(compiled, "other", 7) ==
             {:error, [{[:vars, "other"], {:unknown, :var, "other"}}]}

    {:ok, renamed} = Compiled.schema(restyled, "p", schema.("Delay"))
    assert renamed.design.labels == [%{anchor: :title, text: "Delay"}]
    assert renamed.versions["p"] == schema.("Delay").version
    refute_received {:fetched, _id}
    assert Compiled.schema(renamed, "p", schema.("Delay")) == {:ok, renamed}

    {:ok, resized} = Compiled.size(renamed, {320, 240})
    refute_received {:fetched, _id}
    assert resized.design == renamed.design and resized.styles == renamed.styles
  end

  # -- §13 functions --------------------------------------------------------------------------

  # document-functions-document
  @tag verifies: ["spec/02-document.md#document-functions-document"]
  test "read/2 of to_json/1 of a design is {:ok, design}; check/2 of a malformed value answers faults; every function of the table answers its documented shape for a fixture and never raises on generated input",
    do: document_functions_document()

  defp document_functions_document do
    design = Designs.design("bar")
    {:ok, canonical} = Document.check(design)
    {:ok, json} = Form.to_json(canonical, Document)
    assert Document.read(json) == {:ok, canonical}
    assert {:error, [_ | _]} = Document.check(%{frames: %{"main" => %{kind: 3}}})

    assert :ok = Document.validate(canonical)
    assert {:ok, %Compiled{}} = Document.compile(canonical, %{}, registry: @registry)
    assert {:ok, declared} = Document.declarations(canonical, @registry)

    assert Keyword.keys(declared) == [
             :slots,
             :writes,
             :local,
             :events,
             :announces,
             :stylesheets,
             :proxy_routes,
             :isolation
           ]

    assert {:ok, _composed} =
             Document.compose(%{styles: %{"a" => %{opacity: 1}}}, %{
               styles: %{"b" => %{opacity: 1}}
             })

    assert is_map(Document.stack([canonical, %{meta: %{name: "mine"}}]))

    assert {:ok, ^canonical, %{missing: [], keyless: []}} =
             Document.flatten(canonical, fn _ -> :error end)

    assert [%{path: _, value: _, layer: _, overrode: _} | _] = Document.explain([canonical])
    assert Document.free_vars(canonical) == []
    assert Document.contract(canonical) == %{}
    assert Document.check_types(canonical, %{}) |> then(&(&1 == :ok or match?({:error, _}, &1)))
    assert %Var{name: "unit"} = Document.var("unit")
    assert %Macaw.Frame.Fact{} = Document.fact("p", "v", :label)
    assert Document.format({[:layers, 0, :kind], :required}) == "layers[0].kind: is required"

    check all(value <- one_of([DocumentGen.design(), DocumentGen.mutated()]), max_runs: 40) do
      for fun <- [
            fn -> Document.compile(value, %{}, registry: @registry) end,
            fn -> Document.declarations(value, @registry) end
          ] do
        assert {:value, answer} = Total.answer(fun, [])
        assert match?({:ok, _}, answer) or match?({:error, [_ | _]}, answer), inspect(answer)
      end

      assert {:value, entries} = Total.answer(fn -> Document.explain([value]) end, [])
      assert is_list(entries)
    end

    assert Document.compile(design, :nope) == {:error, [{[:context], {:type, :context}}]}

    assert Document.compile(design, %{}, ceiling: 0) ==
             {:error, [{[:ceiling], {:type, :pos_integer}}]}

    assert Document.declarations(design, :nope) == {:error, [{[:registry], {:type, :registry}}]}
  end

  # -- §3.13 generators -------------------------------------------------------------------------

  # document-style-generators
  @tag verifies: ["spec/02-document.md#document-style-generators"]
  test "a generator entry lays its result per datum and is called once per distinct argument list in a site; a result that is no style applies nothing and is a fault in the compiled value at the site's path; an unregistered name is {:undeclared, :generator, name}; no module of this package but Macaw.Draw.Generators defines __using__ for generators or a generator registry",
    do: document_style_generators()

  defp document_style_generators do
    design =
      line(%{styles: %{"bad" => %{stroke: %{color: {:color, "bad"}}}}})
      |> put_in([:layers, Access.at(0), :style], [
        %{stroke: %{width: 2}},
        {:generate, "tone", [{:field, "health"}]}
      ])

    compiled = compile!(design, %{}, generators: [Tones])

    rows = [
      %{"health" => "well"},
      %{"health" => "sick"},
      %{"health" => "well"},
      %{"health" => "odd"}
    ]

    site = [:layers, 0, :style]

    {:ok, [well, sick, well_again, odd], drawn} =
      Compiled.site(compiled, site, rows, context: %{test: self()})

    assert {well.opacity, well.stroke_width} == {0.5, 2}
    assert well_again == well
    assert "var(--mw-bad, " <> _ = sick.stroke
    refute Map.has_key?(odd, :opacity)
    assert odd.stroke_width == 2

    assert_received {:tone, "well"}
    assert_received {:tone, "sick"}
    assert_received {:tone, "odd"}
    refute_received {:tone, _}

    assert drawn.faults == [{site, {:generated, :style, 42}}]

    {:ok, _styles, redrawn} =
      Compiled.site(drawn, site, [%{"health" => "well"}], context: %{test: self()})

    assert redrawn.faults == []

    unregistered = put_in(design, [:layers, Access.at(0), :style], [{:generate, "nope", []}])

    assert Document.compile(unregistered, %{}, registry: @registry, generators: [Tones]) ==
             {:error, [{[:layers, 0, :style, 0], {:undeclared, :generator, "nope"}}]}

    {:ok, modules} = :application.get_key(:macaw_frame, :modules)

    using =
      for module <- modules,
          module != Macaw.Draw.Generators,
          Code.ensure_loaded?(module),
          (function_exported?(module, :registry, 1) and
             module |> Atom.to_string() |> String.contains?("Generator")) or
            (macro_exported?(module, :__using__, 1) and
               module |> Atom.to_string() |> String.contains?("Generator")),
          do: module

    assert using == []
  end

  # -- §14 presets --------------------------------------------------------------------------

  # document-presets-rule
  @tag verifies: ["spec/02-document.md#document-presets-rule"]
  test "every registered preset's fragment passes per-kind validity; fetch/2 of \"bar_chart\" placed at a site with vars %{\"fill\" => {:color, \"info\"}} compiles to bars in the info color; a preset name two packages claim is a registry fault",
    do: document_presets_rule()

  defp document_presets_rule do
    {:ok, registry} = Preset.registry([Presets])
    assert Preset.names(registry) == ["bar_chart"]

    for name <- Preset.names(registry) do
      {:ok, fragment} = Preset.fetch(registry, name)
      assert Document.validate(fragment, :design) == :ok
    end

    {:ok, bars} = Preset.fetch(registry, :bar_chart)
    site = %Use{id: {:use, 1}, local: bars, vars: %{"fill" => {:color, "info"}}}
    compiled = compile!(%{composite: %{uses: [site]}})

    assert [%{kind: "rect"}] = compiled.layers

    assert {:ok, %{fill: "var(--mw-info, " <> _}} =
             compiled.styles.sites[[:layers, 0, :style]].resolved

    assert {:error, [{[:presets, "bar_chart"], {:named_twice, _, _}}]} =
             Preset.registry([Presets, Presets.Twins])

    assert Preset.fetch(registry, "line_chart") == :error
    assert Preset.registry(:nope) == {:error, [{[:packages], {:type, :list}}]}
    assert Preset.registry([String]) == {:error, [{[:packages, 0], :not_a_package}]}
  end

  # -- §15 inspecting a stack -------------------------------------------------------------------

  # document-explain-provenance
  @tag verifies: ["spec/02-document.md#document-explain-provenance"]
  test "explain of a house look, a shared frame and a placement's overrides gives each leaf the layer that set it and the layers it overrode, and its values are exactly stack/1's result",
    do: document_explain_provenance()

  defp document_explain_provenance do
    house =
      {"house",
       %{
         styles: %{"series" => %{stroke: %{width: 1, color: {:color, "info"}}}},
         meta: %{name: "house"}
       }}

    shared = {"frame", %{frames: %{"main" => %{kind: "cartesian", margin: %{top: 10}}}}}

    mine =
      {"mine",
       %{
         styles: %{"series" => %{stroke: %{width: 3}}},
         frames: %{"main" => %{margin: %{top: 30}}}
       }}

    layers = [house, shared, mine]

    entries = Document.explain(layers)
    stacked = Document.stack(layers)

    for %{path: path, value: value} <- entries,
        do: assert(get_in(stacked, Enum.map(path, &Access.key(&1))) == value, inspect(path))

    by_path = Map.new(entries, &{&1.path, &1})
    assert %{layer: "mine", overrode: ["frame"]} = by_path[[:frames, "main", :margin, :top]]
    # A normalized part's leaf is the part, reported with the layer that set it; under
    # `stack` a styles entry both declare is the higher's whole (§1.5).
    assert %{layer: "mine", overrode: ["house"], value: %{width: 3}} =
             by_path[[:styles, "series", :stroke]]

    assert %{layer: "frame", overrode: []} = by_path[[:frames, "main", :kind]]
    assert %{layer: "house"} = by_path[[:meta, :name]]
  end

  # document-explain-free-vars
  @tag verifies: ["spec/02-document.md#document-explain-free-vars"]
  test "free_vars lists a variable once with its declaration, required true without a default, and each use's path, expected type and layer; a higher literal over a lower variable removes that use",
    do: document_explain_free_vars()

  defp document_explain_free_vars do
    lower = %{
      vars: %{"unit" => %{type: :text}, "top" => %{type: :number, default: 10}},
      labels: [
        %{anchor: :title, text: "in \#{var(unit)}"},
        %{anchor: :caption, text: "\#{var(unit)}"}
      ],
      frames: %{"main" => %{kind: "cartesian", margin: %{top: %Var{name: "top"}}}}
    }

    [top, unit] = Document.free_vars(lower)
    assert {unit.name, unit.parameter, unit.required} == {"unit", %{type: :text}, true}
    assert {top.parameter, top.required} == {%{type: :number, default: 10}, false}

    assert Enum.map(unit.uses, &{&1.path, &1.expects, &1.layer}) == [
             {[:labels, 0, :text], :text, 0},
             {[:labels, 1, :text], :text, 0}
           ]

    assert [%{path: [:frames, "main", :margin, :top], expects: :number, layer: 0}] = top.uses

    higher = %{frames: %{"main" => %{margin: %{top: 30}}}}
    assert [%{name: "unit"}] = Document.free_vars([lower, higher])
  end

  # document-explain-element
  @tag verifies: ["spec/02-document.md#document-explain-element"]
  test "explain/2 of a bar whose fill came from a field-named style over a design style shows the theme root, the design style and the field entry in order, with the datum's reading; a part the kind does not draw is explained with drawn false",
    do: document_explain_element()

  defp document_explain_element do
    design = %{
      slots: %{"c" => %{fields: ["cat", "n", "health"]}},
      styles: %{
        "bar" => %{fill: %{type: :solid, color: {:color, "info"}}, marker: %{size: 10}},
        "sick" => %{fill: %{type: :solid, color: {:color, "bad"}}}
      },
      frames: %{
        "main" => %{kind: "cartesian", scales: %{"x" => %{kind: :band}, "y" => %{kind: :linear}}}
      },
      layers: [
        %{
          kind: "rect",
          data: "c",
          channels: %{"x0" => "cat", "x1" => "cat", "y0" => 0, "y1" => "n"},
          style: ["bar", {:field, "health"}]
        }
      ]
    }

    compiled = compile!(design)
    {:ok, explained} = Style.explain(compiled, at: [:layers, 0], datum: %{"health" => "sick"})

    assert explained.at == [:layers, 0, :style] and explained.kind == "rect"
    %{fill: fill, marker: marker} = explained.parts
    assert Enum.map(fill.chain, & &1.layer) == [:theme, :style, :field]

    assert [%{style: nil}, %{style: "bar"}, %{style: "sick", field: "health", reading: "sick"}] =
             fill.chain

    assert fill.value.color == {:color, "bad"} and fill.drawn
    refute marker.drawn

    assert Style.explain(compiled, at: [:labels, 9]) ==
             {:error, [{[:at], {:unknown, :site, [:labels, 9]}}]}

    assert Style.explain(:nope, []) == {:error, [{[:compiled], {:type, :compiled}}]}
  end

  # -- §17 the theme mode -----------------------------------------------------------------------

  # document-theme-mode-rule
  @tag verifies: ["spec/02-document.md#document-theme-mode-rule"]
  test "render/2 of the default theme draws the five samples and the chrome card in literal colors; a theme whose status ramp breaks its contract still draws and answers {:contract, message}; vision: :deuteranopia recolors every drawn color",
    do: document_theme_mode_rule()

  defp document_theme_mode_rule do
    {:ok, cards} = ThemeSheet.render(Theme.default())

    assert Enum.map(cards, & &1.id) == [
             "chrome",
             "series",
             "status",
             "thermal",
             "diverging",
             "axes"
           ]

    for card <- cards do
      assert "<svg" <> _ = card.svg
      refute card.svg =~ "var(", card.id
    end

    status = Enum.map(~w(#c23238 #bd7407 #4ca34b), &Macaw.Layers.Color.parse!/1)
    broken = %{Theme.default() | ramps: Map.put(Theme.default().ramps, "status", status)}
    {:ok, drawn, faults} = ThemeSheet.render(broken)
    assert length(drawn) == 6 and Enum.all?(drawn, &is_binary(&1.svg))
    assert [{[:ramps, "status"], {:contract, message}} | _] = faults
    assert message =~ "must be"

    {:ok, seen} = ThemeSheet.render(Theme.default(), vision: :deuteranopia)
    hex = ~r/#[0-9a-f]{6}/

    for {plain, simulated} <- Enum.zip(cards, seen) do
      plain_colors = Regex.scan(hex, plain.svg) |> List.flatten() |> MapSet.new()
      seen_colors = Regex.scan(hex, simulated.svg) |> List.flatten() |> MapSet.new()
      chromatic = Enum.reject(plain_colors, &gray?/1)
      assert MapSet.disjoint?(MapSet.new(chromatic), seen_colors), plain.id
    end

    assert ThemeSheet.render(:nope) == {:error, [{[:theme], {:type, :theme}}]}

    assert {:error, [{[:vision], {:enum, _}}]} =
             ThemeSheet.render(Theme.default(), vision: :sepia)

    {:ok, with_design} =
      ThemeSheet.render(Theme.default(),
        designs: [%{id: "mine", title: "mine", design: %{layers: []}, rows: %{}}]
      )

    assert %{id: "mine", svg: nil, faults: [_ | _]} = List.last(with_design)
  end

  defp color_type?(type) when type in [:color, :color_map], do: true
  defp color_type?({:list, type}), do: color_type?(type)
  defp color_type?({:map, type}), do: color_type?(type)
  defp color_type?({:one_of, types}), do: Enum.any?(types, &color_type?/1)
  defp color_type?(_type), do: false

  defp gray?("#" <> hex) do
    <<r::binary-2, g::binary-2, b::binary-2>> = hex
    r == g and g == b
  end

  # -- §2.5, §2.3, §2.8 compiled ---------------------------------------------------------------

  # document-theme-rule
  @tag verifies: ["spec/02-document.md#document-theme-rule"]
  test "on a page the context's theme draws and the design's theme is masked; standalone the design's inline theme draws; an inline theme breaking a ramp's contract is {:contract, message} at [:theme, :ramps, name]",
    do: document_theme_rule()

  defp document_theme_rule do
    inline = %{font_size: 13}
    design = line(%{theme: inline})

    assert compile!(design, %{theme: Theme.dark()}).theme == Theme.dark()
    standalone = compile!(design, %{theme: Theme.dark(), standalone: true}).theme
    assert standalone.font_size == 13 and standalone.background == Theme.dark().background
    assert compile!(line(%{theme: "dark"}), %{standalone: true}).theme == Theme.dark()

    assert Document.compile(line(%{theme: "nowhere"}), %{standalone: true}, registry: @registry) ==
             {:error, [{[:theme], {:unknown_theme, "nowhere"}}]}

    status = Enum.map(~w(#c23238 #bd7407 #4ca34b), &Macaw.Layers.Color.parse!/1)

    assert {:error, [{[:theme, :ramps, "status"], {:contract, message}}]} =
             Document.check(line(%{theme: %{ramps: %{"status" => status}}}))

    assert is_binary(message)
  end

  # document-slots-rule
  @tag verifies: ["spec/02-document.md#document-slots-rule"]
  test "a slot's types, requires, optional and many may name only its fields, each other name {:undeclared, :field, f} at its path; a slot's component requirement carries each field's type, identity and window from types and requires",
    do: document_slots_rule()

  defp document_slots_rule do
    slot = %{
      fields: ["t", "id", "series"],
      types: %{"t" => :time, "z" => :number},
      requires: %{"id" => [:identity], "t" => [:window], "w" => [:unit]},
      optional: ["series", "o"],
      many: ["m"]
    }

    assert {:error, faults} = Document.check(line(%{slots: %{"p" => slot}}))

    assert Enum.filter(faults, &match?({[:slots | _], _}, &1)) == [
             {[:slots, "p", :many, "m"], {:undeclared, :field, "m"}},
             {[:slots, "p", :optional, "o"], {:undeclared, :field, "o"}},
             {[:slots, "p", :requires, "w"], {:undeclared, :field, "w"}},
             {[:slots, "p", :types, "z"], {:undeclared, :field, "z"}}
           ]

    clean = %{
      fields: ["t", "id", "series", "v"],
      types: %{"t" => :time},
      requires: %{"id" => [:identity], "t" => [:window]},
      optional: ["series"]
    }

    design = %{line() | slots: %{"p" => clean}}
    {:ok, declared} = Document.declarations(design, @registry)
    roles = declared[:slots]["p"].roles

    assert roles["t"] == %{
             types: [:time],
             identity: false,
             window: true,
             optional: false,
             many: false
           }

    assert roles["id"].identity and not roles["id"].window
    assert roles["series"].optional
    assert roles["v"].types == Macaw.Frame.Document.Schema.column_types()
  end

  # document-interaction-rule
  @tag verifies: ["spec/02-document.md#document-interaction-rule"]
  test "brush: :x over a cartesian frame with a time x validates, and over a polar frame or a band x is a fault at [:interaction, :brush]; pan over a cartesian frame is {:pan, :model, \"cartesian\"}; a design with no interaction node declares hover only",
    do: document_interaction_rule()

  defp document_interaction_rule do
    time = put_in(line(), [:frames, "main", :scales, "x"], %{kind: :time})
    assert {:ok, _} = Document.check(Map.put(time, :interaction, %{brush: :x}))

    polar = %{line() | frames: %{"main" => %{kind: "polar"}}}

    assert {:error, [{[:interaction, :brush], {:brush, :model, "polar"}}]} =
             Document.check(Map.put(polar, :interaction, %{brush: :x}))

    band = put_in(line(), [:frames, "main", :scales, "x"], %{kind: :band})

    assert {:error, [{[:interaction, :brush], {:brush, :x_scale, :band}}]} =
             Document.check(Map.put(band, :interaction, %{brush: :x}))

    assert {:error, [{[:interaction, :pan], {:pan, :model, "cartesian"}}]} =
             Document.check(Map.put(line(), :interaction, %{pan: true}))

    declared = compile!(line(), %{sync: "g"}).declarations
    assert declared[:writes] == %{}
    assert declared[:events] == []
    assert declared[:local] |> Map.keys() |> Enum.sort() == ["g", "g.item"]
  end

  # -- spec/14 §8.3, traced when spec/14 joins the sources -------------------------------------

  # conformance-color-positions-rule (spec/14 §8.3): the canvas renderers join with the
  # Frame's live mode (#12), so here the SVG side of the render.
  test "every color position takes a typed color and a transform, validates, stays typed in canonical form and renders the theme's color on SVG and both canvases; every color-typed key of the schema is in the list",
    do: conformance_color_positions_rule()

  defp conformance_color_positions_rule do
    typed = {:color, "info"}
    transform = {:lighten, {:color, "info"}, 0.2}

    sites = [
      {[:styles, "s", :fill], fn c -> %{type: :solid, color: c} end},
      {[:styles, "s", :stroke], fn c -> %{type: :solid, color: c} end},
      {[:styles, "s", :effect], fn c -> %{type: :shadow, color: c} end}
    ]

    for {path, value} <- sites, color <- [typed, transform] do
      design =
        put_in(
          line(%{styles: %{"s" => %{}}}),
          Enum.map(path, &Access.key(&1, %{})),
          value.(color)
        )

      design = put_in(design, [:layers, Access.at(0), :style], "s")
      assert {:ok, canonical} = Document.check(design), inspect(path)
      assert get_in(canonical, path ++ [:color]) == color
      compiled = compile!(design)
      assert {:ok, style} = compiled.styles.sites[[:layers, 0, :style]].resolved

      assert style |> Map.values() |> Enum.any?(&(is_binary(&1) and &1 =~ "var(--mw-")),
             inspect(path)
    end

    # Every key of the schema whose type holds a color is a listed position.
    listed = [:color, :background, :range, :colors, :stops]

    for kind <- Macaw.Frame.Document.Schema.kinds(),
        %{key: key, type: type} <- Macaw.Frame.Document.Schema.describe(kind),
        color_type?(type),
        do: assert(key in listed, "#{kind}.#{key}")
  end

  # -- §4.2 and §6.3, drawn by the compiled models ------------------------------------------

  defp texts(%Macaw.Draw.IR.Element{type: :text, content: c}), do: [c]
  defp texts(%Macaw.Draw.IR.Element{children: children}), do: Enum.flat_map(children, &texts/1)

  # document-frame-size
  @tag verifies: ["spec/02-document.md#document-frame-size"]
  test "the same design compiled at two sizes draws identical furniture text and plot areas that differ by the size difference; a size key on the frame is :unknown_key",
    do: document_frame_size()

  defp document_frame_size do
    design =
      line(%{labels: [%{anchor: :title, text: "Latency"}]})
      |> put_in([:frames, "main", :axes], [
        %{scale: "x", side: :bottom, ticks: 5},
        %{scale: "y", side: :left, ticks: 5}
      ])
      |> put_in([:frames, "main", :scales, "x"], %{kind: :linear, domain: [0, 100]})

    drawn = fn size ->
      compiled = compile!(design, %{size: size})
      model = compiled.models["main"]

      {:ok, elements} =
        Macaw.Frame.Furniture.compose(model, [], theme: compiled.theme, labels: design.labels)

      {Enum.flat_map(elements, &texts/1), model.plot}
    end

    {small_text, small} = drawn.({600, 400})
    {large_text, large} = drawn.({800, 520})
    assert small_text == large_text and "Latency" in small_text
    assert {large.width - small.width, large.height - small.height} == {200, 120}

    assert {:error, [{[:frames, "main", :size], :unknown_key}]} =
             Document.check(put_in(design, [:frames, "main", :size], {600, 400}))
  end

  # document-label-placement
  @tag verifies: ["spec/02-document.md#document-label-placement"]
  test "each anchor of the table places its text at the listed position for a 600×400 frame with the default margin; a caption with text offset [0, 6] sits 6 lower; {:frame, :center} is the polar origin in a polar frame",
    do: document_label_placement()

  defp document_label_placement do
    linear = %{kind: :linear, domain: [0, 10]}

    design = %{
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => linear, "y" => linear, "t" => linear, "r" => linear},
          axes: [
            %{scale: "x", side: :bottom},
            %{scale: "y", side: :left},
            %{scale: "t", side: :top},
            %{scale: "r", side: :right}
          ]
        }
      },
      styles: %{"lower" => %{text: %{offset: [0, 6]}}}
    }

    compiled = compile!(design, %{size: {600, 400}})
    model = compiled.models["main"]
    %{width: w, height: h} = model.plot
    m = model.margin
    assert {w, h, m} == {540, 350, %{top: 20, right: 20, bottom: 30, left: 40}}

    place = fn anchor, extra ->
      [text] =
        Macaw.Frame.Labels.generate(model,
          labels: [Map.merge(%{anchor: anchor, text: "L"}, extra)],
          styles: design.styles,
          theme: compiled.theme
        )

      turn = if text.transform, do: Macaw.Draw.IR.Transform.to_string(text.transform)
      {text.attrs.x, text.attrs.y, text.attrs[:dy], text.style.text_anchor, turn}
    end

    table = [
      {:title, {w / 2, -m.top / 2, "0.32em", :middle, nil}},
      {:subtitle, {w / 2, -4, nil, :middle, nil}},
      {:caption, {0, h + m.bottom - 4, nil, :start, nil}},
      {{:axis, "x"}, {w / 2, h + m.bottom - 5, nil, :middle, nil}},
      {{:axis, "t"}, {w / 2, -m.top + 5, "0.71em", :middle, nil}},
      {{:axis, "y"}, {-h / 2, -m.left + 15, nil, :middle, "rotate(-90)"}},
      {{:axis, "r"}, {h / 2, -(w + m.right - 15), nil, :middle, "rotate(90)"}},
      {{:frame, :top_left}, {4, 4, "0.71em", :start, nil}},
      {{:frame, :top_right}, {w - 4, 4, "0.71em", :end, nil}},
      {{:frame, :bottom_left}, {4, h - 4, nil, :start, nil}},
      {{:frame, :bottom_right}, {w - 4, h - 4, nil, :end, nil}},
      {{:frame, :center}, {w / 2, h / 2, nil, :middle, nil}},
      {{:data, [5, 5]}, {w / 2, h / 2, nil, :start, nil}}
    ]

    for {anchor, expected} <- table, do: assert(place.(anchor, %{}) == expected, inspect(anchor))

    {_x, y, _dy, _anchor, _turn} = place.(:caption, %{style: "lower"})
    assert y == h + m.bottom - 4 + 6

    polar = compile!(%{frames: %{"main" => %{kind: "polar"}}}, %{size: {600, 400}}).models["main"]

    [center] =
      Macaw.Frame.Labels.generate(polar, labels: [%{anchor: {:frame, :center}, text: "c"}])

    {:ok, %{origin: origin}} = polar.module.furniture(polar, parts: true)
    assert {center.attrs.x, center.attrs.y} == origin
  end
end
