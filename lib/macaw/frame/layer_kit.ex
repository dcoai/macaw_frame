defmodule Macaw.Frame.LayerKit do
  @moduledoc """
  The layer kit (spec/04 §3): the checks every layer kind passes, as every component
  passes `Macaw.Component.Conformance`, and shaped the same way.

  It ships in `lib/` so a package author runs it in their own CI. `check(check, kind,
  opts)` answers one check's findings, `[]` for a kind that passes; `check(kind, opts)`
  runs every check of `checks/0`; `format/1` words a finding as one line; `use
  Macaw.Frame.LayerKit, kind: …` writes one test per check. A misuse of the kit (an unknown
  check, a module that is not a kind, bad fixtures) is a finding `{:kit, {path, fault}}`,
  never a raise. The kit renders through the scene and the SVG renderer (spec/10) and
  reads the SVG's tags and attributes itself (`lazy_html` is not a dependency). The canvas
  targets join `:golden` when they are registered (proposal #12); until then it compares
  the SVG alone.

  ## Fixtures

  A kind ships a fixture set (`fixtures:`, else the kind's `fixtures/0` when it exports
  one): one fixture per distinct shape of its declarations, and at least one per model it
  draws in. A fixture is `%{name, layer, model, rows, schema, size}` (and optionally
  `theme`, `served`): the layer node; the frame node its model realizes from (`%{kind:
  "cartesian", scales: …}`); the rows, a `Macaw.Data.Table` or row maps (the kit also
  builds the same rows as a chunked table of several chunks); the slot's
  `Macaw.Data.Schema` or `nil`; the size `{width, height}`. Both built-in themes run
  (`Macaw.Layers.Theme.default/0` and `dark/0`) unless the fixture names one.

  ## The checks, in order

  `:declarations`, `:validation`, `:socketless`, `:budget`, `:summary`, `:theme_roles`,
  `:no_inline_style`, `:columns`, `:no_decode`, `:series`, `:never_raises`, `:golden`: each as spec/04
  §3's table says. Findings are `{check, {where, what}}`, `where` naming the fixture, the
  model, the renderer and the theme: `{:columns, {{"fixture 2", :polar, :svg, :default},
  {:row_read, :get, 412}}}`.

  ## Options

    * `fixtures:` the fixture set;
    * `goldens:` the directory the `:golden` check reads, `test/support/golden/layers` by
      default, each fixture's SVG at `<kind>/<fixture>-<theme>.svg`; `write: true`
      records them instead (a deliberate regeneration);
    * `registry:` the frame document's registry the `:validation` check validates
      through (`Macaw.Frame.Layers.document/1` of `[]` with the kind added).
  """

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Coordinates, Document, Layer, Layers}
  alias Macaw.Frame.Layer.{Budget, Channel, Summary}
  alias Macaw.Layers.Theme

  @checks [
    :declarations,
    :validation,
    :socketless,
    :budget,
    :summary,
    :theme_roles,
    :no_inline_style,
    :columns,
    :no_decode,
    :series,
    :never_raises,
    :golden
  ]

  @parts [:fill, :stroke, :marker, :font, :text, :curve]
  @targets [:svg, :canvas, :binary]
  # Each kind's budget class (spec/04 §1.10, §5.1): the first cut's and the second's.
  @classes %{
    "line" => :continuous,
    "area" => :continuous,
    "percentile_band" => :continuous,
    "rect" => :bars,
    "band" => :bars,
    "rose" => :bars,
    "x_band" => :row,
    "rule" => :row,
    "symbol" => :row,
    "circle" => :row,
    "needle" => :row,
    "arc" => :row,
    "path" => :row,
    "text" => :row,
    "choose" => :row,
    "tiles" => :none,
    "box" => :bars,
    "violin" => :continuous,
    "candle" => :candles,
    "interval" => :row,
    "segment" => :row,
    "polyline" => :row,
    "flow" => :row,
    "node" => :row,
    "edge" => :row,
    "lane" => :row,
    "grid" => :row
  }
  @row_reads [{Table, :get, 2}, {Table, :row, 2}, {Table, :rows, 1}]
  @decodes [{Table, :column, 2}]
  @raw_roles [:series, :geometry, :text, :color]
  @model_nodes %{
    "cartesian" => %{kind: "cartesian"},
    "polar" => %{kind: "polar"},
    "geographic" => %{kind: "geographic"}
  }

  @typedoc "Where a finding is: the fixture, the model, the renderer and the theme."
  @type where :: {String.t(), atom(), :svg, atom()} | list()
  @typedoc "A finding of the kit (§3)."
  @type finding :: {atom(), {where(), term()}}

  @doc "The kit's checks, in order."
  @spec checks() :: [atom(), ...]
  def checks, do: @checks

  @doc "Every check's findings for a kind (§3): `[]` for a kind that passes every one."
  @spec check(term(), keyword()) :: [finding()]
  def check(kind, opts \\ []) when is_list(opts) do
    case setup(kind, opts) do
      {:ok, setup} -> Enum.flat_map(@checks, &run(&1, setup))
      {:error, findings} -> findings
    end
  end

  @doc "One check's findings for a kind (§3); an unknown check is a kit finding."
  @spec check(term(), term(), keyword()) :: [finding()]
  def check(check, kind, opts) when check in @checks and is_list(opts) do
    case setup(kind, opts) do
      {:ok, setup} -> run(check, setup)
      {:error, findings} -> findings
    end
  end

  def check(check, _kind, opts) when is_list(opts),
    do: [{:kit, {[:check], {:unknown, :check, check}}}]

  def check(_check, _kind, _opts), do: [{:kit, {[:opts], {:type, :keyword}}}]

  @doc """
  A finding as one line.

      iex> Macaw.Frame.LayerKit.format({:columns, {{"fixture 2", :polar, :svg, :default}, {:row_read, :get, 412}}})
      "columns: fixture 2 (polar, svg, default): {:row_read, :get, 412}"
      iex> Macaw.Frame.LayerKit.format({:kit, {[:check], {:unknown, :check, :nope}}})
      "kit: check: {:unknown, :check, :nope}"
  """
  @spec format(term()) :: String.t()
  def format({check, {{fixture, model, renderer, theme}, what}}),
    do: "#{check}: #{fixture} (#{model}, #{renderer}, #{theme}): #{words(what)}"

  def format({check, {path, what}}) when is_list(path),
    do: "#{check}: #{Enum.map_join(path, ".", &inspect_key/1)}: #{words(what)}"

  def format(other), do: words(other)

  defp words(term), do: inspect(term, limit: 8, printable_limit: 120)

  defp inspect_key(key) when is_atom(key), do: Atom.to_string(key)
  defp inspect_key(key) when is_binary(key), do: key
  defp inspect_key(key), do: inspect(key)

  @doc false
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @layer_kit opts

      for check <- Macaw.Frame.LayerKit.checks() do
        @tag layer_kit: check
        test "layer kit: #{inspect(Keyword.fetch!(opts, :kind))} passes #{check}" do
          opts = @layer_kit
          write? = System.get_env("MACAW_FRAME_GOLDEN_WRITE") == "1"
          opts = Keyword.put_new(opts, :write, write?)

          findings =
            Macaw.Frame.LayerKit.check(unquote(check), Keyword.fetch!(opts, :kind), opts)

          assert findings == [],
                 Enum.map_join(findings, "\n", &Macaw.Frame.LayerKit.format/1)
        end
      end
    end
  end

  # -- setup --------------------------------------------------------------------------------

  defp setup(kind, opts) do
    cond do
      not Layer.kind?(kind) ->
        {:error, [{:kit, {[:kind], {:not_a_kind, kind}}}]}

      true ->
        fixtures =
          Keyword.get_lazy(opts, :fixtures, fn ->
            if function_exported?(kind, :fixtures, 0), do: kind.fixtures(), else: []
          end)

        case fixtures(fixtures) do
          {:ok, fixtures} ->
            {:ok,
             %{
               kind: kind,
               name: Atom.to_string(kind.name()),
               fixtures: fixtures,
               goldens: Keyword.get(opts, :goldens, "test/support/golden/layers"),
               write: Keyword.get(opts, :write, false) == true,
               registry: Keyword.get(opts, :registry)
             }}

          {:error, findings} ->
            {:error, findings}
        end
    end
  end

  defp fixtures(list) when is_list(list) and list != [] do
    {good, bad} =
      list
      |> Enum.with_index()
      |> Enum.map(fn {fixture, i} -> fixture(fixture, i) end)
      |> Enum.split_with(&match?({:ok, _}, &1))

    case bad do
      [] -> {:ok, Enum.map(good, &elem(&1, 1))}
      _ -> {:error, for({:error, finding} <- bad, do: finding)}
    end
  end

  defp fixtures([]), do: {:error, [{:kit, {[:fixtures], :empty}}]}
  defp fixtures(_other), do: {:error, [{:kit, {[:fixtures], {:type, :list}}}]}

  defp fixture(%{name: name, layer: %{} = layer, model: %{} = model, size: {w, h}} = f, i)
       when is_binary(name) and is_number(w) and is_number(h) do
    case table(Map.get(f, :rows, [])) do
      {:ok, table} ->
        {:ok,
         f
         |> Map.merge(%{table: table, layer: layer, model: model, index: i})
         |> Map.put_new(:schema, nil)
         |> Map.put_new(:served, %{})}

      {:error, faults} ->
        {:error, {:kit, {[:fixtures, i, :rows], faults}}}
    end
  end

  defp fixture(_fixture, i), do: {:error, {:kit, {[:fixtures, i], {:type, :fixture}}}}

  defp table(%Table{} = table), do: {:ok, table}
  defp table(rows) when is_list(rows), do: Table.from(rows)
  defp table(_rows), do: {:error, [{[], {:type, :rows}}]}

  # -- running a fixture ---------------------------------------------------------------------

  defp themes(fixture) do
    case Map.get(fixture, :theme) do
      %Theme{} = theme -> [{:fixture, theme}]
      _none -> [{:default, Theme.default()}, {:dark, Theme.dark()}]
    end
  end

  defp model_name(fixture), do: fixture.model |> Map.get(:kind) |> to_string() |> atom_of()

  defp atom_of("cartesian"), do: :cartesian
  defp atom_of("polar"), do: :polar
  defp atom_of("geographic"), do: :geographic
  defp atom_of("layout"), do: :layout
  defp atom_of("facet"), do: :facet
  defp atom_of(_other), do: :other

  defp where(fixture, theme), do: {fixture.name, model_name(fixture), :svg, theme}

  # The fixture's layer checked and its model realized over its table in a theme:
  # `{:ok, %{layer, model, table}}` or `{:error, reason}`.
  defp prepared(setup, fixture, theme, table \\ nil) do
    table = table || fixture.table
    {:ok, models} = Coordinates.registry([])

    channels =
      fixture.layer
      |> Map.get(:channels, %{})
      |> Map.new(fn {k, v} -> {to_string(k), Layer.reading(v)} end)

    inputs = %{
      layers: [
        %{
          index: 0,
          kind: setup.name,
          channels: channels,
          scales: Map.get(fixture.layer, :scales, %{}),
          offset: Map.get(fixture.layer, :offset, %{}),
          slot: "s",
          table: table,
          label: Map.get(fixture.layer, :label)
        }
      ],
      slots: %{"s" => %{table: table, schema: fixture.schema, served: fixture.served}},
      design: %{frames: %{"main" => fixture.model}}
    }

    with {:ok, model} <-
           Coordinates.realize(models, fixture.model, inputs,
             name: "main",
             size: fixture.size,
             theme: theme
           ),
         {:ok, layer} <-
           Layer.checked(fixture.layer,
             kind: setup.kind,
             theme: theme,
             schema: fixture.schema,
             served: fixture.served
           ) do
      {:ok, %{layer: Map.put(layer, "frame", "main"), model: model, table: table}}
    end
  end

  defp drawn(setup, fixture, theme, table \\ nil) do
    with {:ok, %{layer: layer, model: model, table: table}} <-
           prepared(setup, fixture, theme, table),
         {:ok, {:ok, %Element{} = group}} <-
           answer(fn -> setup.kind.draw(layer, table, model) end) do
      {w, h} = fixture.size

      case Render.to_string(Element.root(w, h, children: [group]), :svg, []) do
        {:ok, svg} -> {:ok, %{group: group, svg: svg, layer: layer, model: model, table: table}}
        {:error, faults} -> {:error, {:render, faults}}
      end
    else
      {:ok, {:error, faults}} -> {:error, {:refused, faults}}
      {:ok, other} -> {:error, {:not_a_group, other}}
      {:error, reason} -> {:error, reason}
      {:raised, raised} -> {:error, {:raised, raised}}
    end
  end

  # Every fixture in every theme drawn, a finding for each that does not draw.
  defp each_drawn(check, setup, fun) do
    for fixture <- setup.fixtures, {theme_name, theme} <- themes(fixture) do
      case drawn(setup, fixture, theme) do
        {:ok, drawn} -> Enum.map(fun.(fixture, theme_name, drawn), &{check, &1})
        {:error, reason} -> [{check, {where(fixture, theme_name), {:draw, reason}}}]
      end
    end
    |> List.flatten()
  end

  # -- the checks ------------------------------------------------------------------------------

  defp run(:declarations, %{kind: kind}) do
    channels = kind.channels()
    names = for %Channel{name: name} <- channels, do: name

    channel_faults =
      Enum.flat_map(Enum.with_index(channels), fn {channel, i} ->
        for fault <- Channel.check(channel), do: {[:channels, i], fault}
      end) ++
        if(length(Enum.uniq(names)) == length(channels),
          do: [],
          else: [{[:channels], :names_twice}]
        )

    option_faults =
      for {{key, option}, i} <- Enum.with_index(kind.options()),
          not (is_binary(key) and is_struct(option, Option) and option.type != nil),
          do: {[:options, i], {:type, :option}}

    vocab = [
      {models?(kind.models()), {[:models], {:type, :models}}},
      {is_list(kind.parts()) and Enum.all?(kind.parts(), &(&1 in @parts)),
       {[:parts], {:enum, @parts}}},
      {kind.paint() in [:fill, :stroke, nil], {[:paint], {:enum, [:fill, :stroke, nil]}}},
      {is_list(kind.targets()) and kind.targets() != [] and
         Enum.all?(kind.targets(), &(&1 in @targets)), {[:targets], {:enum, @targets}}},
      {is_boolean(kind.closed?()), {[:closed?], {:type, :boolean}}},
      {is_boolean(kind.bend?()), {[:bend?], {:type, :boolean}}},
      {kind.order() in [:beneath, :normal], {[:order], {:enum, [:beneath, :normal]}}},
      {declarations(kind) == declarations(kind), {[], :unstable}}
    ]

    vocab_faults = for {false, fault} <- vocab, do: fault

    for fault <- channel_faults ++ option_faults ++ vocab_faults,
        do: {:declarations, fault}
  end

  defp run(:validation, setup) do
    registry = setup.registry || registry(setup)

    Enum.flat_map(setup.fixtures, fn fixture ->
      where = where(fixture, :default)
      design = design(fixture, fixture.layer)

      case answer(fn -> Document.check(design, registry: registry) end) do
        {:ok, {:ok, _checked}} ->
          missing(setup, fixture, registry) ++
            undeclared(setup, fixture, registry) ++ outside(setup, fixture, registry)

        {:ok, {:error, faults}} ->
          [{:validation, {where, {:refused, faults}}}]

        {:raised, raised} ->
          [{:validation, {where, {:raised, raised}}}]
      end
    end)
  end

  defp run(:socketless, setup) do
    each_drawn(:socketless, setup, fn fixture, theme, drawn ->
      where = where(fixture, theme)

      again =
        case drawn(setup, fixture, theme_of(fixture, theme)) do
          {:ok, %{svg: svg}} -> svg
          _other -> nil
        end

      for {bad?, what} <- [
            {String.contains?(drawn.svg, "<script"), :script},
            {String.contains?(drawn.svg, "<canvas"), :canvas},
            {String.contains?(drawn.svg, "phx-hook"), :hook},
            {Regex.match?(~r/\ssrc="/, drawn.svg), :client_asset},
            {again != drawn.svg, :not_reproducible}
          ],
          bad?,
          do: {where, what}
    end)
  end

  defp run(:budget, setup) do
    kind = setup.kind
    class = Map.get(@classes, setup.name)

    Enum.flat_map(setup.fixtures, fn fixture ->
      where = where(fixture, :default)

      case prepared(setup, fixture, Theme.default()) do
        {:ok, %{layer: layer, model: model}} ->
          hints = for w <- [320, 640, 1280], do: kind.budget(layer, w)

          table_faults =
            cond do
              class != nil and hints != Enum.map([320, 640, 1280], &Budget.hint(class, &1)) ->
                [{where, {:hint, hints}}]

              hints == [nil, nil, nil] ->
                []

              not Enum.all?(hints, &(is_integer(&1) and &1 >= 1)) or hints != Enum.sort(hints) ->
                [{where, {:not_monotone, hints}}]

              true ->
                []
            end

          drawn_faults =
            case kind.budget(layer, round(model.plot.width)) do
              n when is_integer(n) and n > 0 and fixture.table.size > 0 ->
                budget_drawn(setup, fixture, min(n, 4096), where)

              _none ->
                []
            end

          Enum.map(table_faults ++ drawn_faults, &{:budget, &1})

        {:error, reason} ->
          [{:budget, {where, {:prepare, reason}}}]
      end
    end)
  end

  defp run(:summary, setup) do
    each_drawn(:summary, setup, fn fixture, theme, drawn ->
      where = where(fixture, theme)

      case answer(fn -> setup.kind.summary(drawn.layer, drawn.table, drawn.model) end) do
        {:ok, %Summary{} = summary} ->
          keyed = keyed(drawn.group)
          rows = keyed |> Enum.map(&Map.get(&1.attrs, "data-row")) |> Enum.uniq()
          path_per_series? = path_per_series?(setup, drawn.layer)
          size = Table.size(drawn.table)

          [
            {not summary.auxiliary and not path_per_series? and summary.count != length(rows),
             {where, {:count, summary.count, length(rows)}}},
            {Enum.any?(summary.extremes, fn e ->
               Enum.any?([e.least, e.greatest], &(&1 != nil and (&1 < 0 or &1 >= size)))
             end), {where, :extremes}},
            {Enum.any?(summary.reach, fn i ->
               if path_per_series?,
                 do: not (is_integer(i) and i >= 0 and i < size),
                 else: Integer.to_string(i) not in rows
             end), {where, :reach}},
            {setup.kind.budget(drawn.layer, 100) != nil and unkeyed(drawn.group) != [],
             {where, {:unkeyed, length(unkeyed(drawn.group))}}}
          ]
          |> Enum.filter(&elem(&1, 0))
          |> Enum.map(&elem(&1, 1))

        {:ok, other} ->
          [{where, {:not_a_summary, other}}]

        {:raised, raised} ->
          [{where, {:raised, raised}}]
      end
    end)
  end

  defp run(:theme_roles, setup) do
    each_drawn(:theme_roles, setup, fn fixture, theme, drawn ->
      where = where(fixture, theme)

      literals =
        for {tag, attrs} <- tags(drawn.svg),
            {key, value} <- attrs,
            key in ["fill", "stroke", "stop-color", "flood-color", "color"],
            not role?(value),
            not Map.has_key?(attrs, "data-mw-cue"),
            do: {where, {:literal, tag, key, value}}

      geometry =
        if theme == :default and Map.get(fixture, :theme) == nil do
          case drawn(setup, fixture, Theme.dark()) do
            {:ok, dark} ->
              if geometry(dark.svg) == geometry(drawn.svg),
                do: [],
                else: [{where, :theme_moves_geometry}]

            _none ->
              []
          end
        else
          []
        end

      literals ++ geometry
    end)
  end

  defp run(:no_inline_style, setup) do
    each_drawn(:no_inline_style, setup, fn fixture, theme, drawn ->
      where = where(fixture, theme)

      for {bad?, what} <- [
            {Regex.match?(~r/\sstyle="/, drawn.svg), :style_attribute},
            {String.contains?(drawn.svg, "<style"), :style_element},
            {Regex.match?(~r/\son[a-z]+="/, drawn.svg), :event_attribute}
          ],
          bad?,
          do: {where, what}
    end)
  end

  # Each draw's row reads counted, every draw of the check in its one trace session.
  defp run(:columns, setup) do
    in_session(@row_reads, fn session -> columns(setup, session) end)
  end

  # A kind places its numbers from their packed columns (spec/04 §1.3, macaw_frame#62):
  # drawn over each fixture and its chunked table, it decodes no `:number`, `:time` or
  # `:point` column a channel places; a raw reading (a series, a text, a geometry, a
  # color) is a term and may be.
  defp run(:no_decode, setup) do
    in_session(@decodes, fn session -> no_decode(setup, session) end)
  end

  defp run(:series, setup) do
    each_drawn(:series, setup, fn fixture, theme, drawn ->
      where = where(fixture, theme)
      reading = drawn.layer |> Map.get("channels", %{}) |> Map.get("series")
      series = if reading, do: series_column(drawn.table, reading)

      for element <- keyed(drawn.group) ++ labels(drawn.group),
          fault = series_fault(element, series),
          fault != nil,
          do: {where, fault}
    end)
  end

  defp run(:never_raises, setup) do
    kind = setup.kind

    Enum.flat_map(setup.fixtures, fn fixture ->
      where = where(fixture, :default)

      for variant <- variants(fixture),
          {fun, args} <- calls(setup, kind, variant),
          {:raised, raised} <- [answer(fn -> apply(kind, fun, args) end)],
          do: {:never_raises, {where, {fun, variant.name, raised}}}
    end)
  end

  defp run(:golden, setup) do
    each_drawn(:golden, setup, fn fixture, theme, drawn ->
      file = Path.join([setup.goldens, setup.name, "#{slug(fixture.name)}-#{theme}.svg"])

      cond do
        setup.write ->
          with :ok <- File.mkdir_p(Path.dirname(file)), :ok <- File.write(file, drawn.svg) do
            []
          else
            {:error, reason} -> [{where(fixture, theme), {:unwritten, file, reason}}]
          end

        true ->
          case File.read(file) do
            {:ok, golden} when golden == drawn.svg -> []
            {:ok, _golden} -> [{where(fixture, theme), {:differs, file}}]
            {:error, reason} -> [{where(fixture, theme), {:no_golden, file, reason}}]
          end
      end
    end)
  end

  # -- the checks' parts ----------------------------------------------------------------------

  # Every fixture drawn over its table and its chunked table, each draw traced in
  # `session`: its row reads counted.
  defp columns(setup, session) do
    Enum.flat_map(setup.fixtures, fn fixture ->
      where = where(fixture, :default)
      tables = [fixture.table, chunked(fixture.table)]

      Enum.flat_map(tables, fn table ->
        case prepared(setup, fixture, Theme.default(), table) do
          {:ok, %{layer: layer, model: model, table: table}} ->
            counts = row_reads(session, fn -> setup.kind.draw(layer, table, model) end)

            for {{_m, fun, _a}, n} <- counts, n > 0, do: {:columns, {where, {:row_read, fun, n}}}

          {:error, reason} ->
            [{:columns, {where, {:prepare, reason}}}]
        end
      end) ++ chunked_same(setup, fixture, where)
    end)
  end

  # Every fixture drawn over its table and its chunked table, each draw traced in
  # `session`: the placed numeric columns it decodes itself.
  defp no_decode(setup, session) do
    Enum.flat_map(setup.fixtures, fn fixture ->
      where = where(fixture, :default)

      Enum.flat_map([fixture.table, chunked(fixture.table)], fn table ->
        case prepared(setup, fixture, Theme.default(), table) do
          {:ok, %{layer: layer, model: model, table: table}} ->
            placed = placed_fields(setup.kind, layer)

            traced_calls(session, fn -> setup.kind.draw(layer, table, model) end)
            |> Enum.flat_map(fn {_mfa, [read, name], caller} ->
              # A gather of the rows an edge names (`Table.rows_at/2`) decodes inside
              # macaw_data, those rows only: what the kit counts is the kind's own.
              if name in placed and not data?(caller) and
                   Table.column_type(read, name) in [:number, :time, :point],
                 do: [name],
                 else: []
            end)
            |> Enum.frequencies()
            |> Enum.map(fn {name, n} -> {:no_decode, {where, {:decoded, name, n}}} end)

          {:error, reason} ->
            [{:no_decode, {where, {:prepare, reason}}}]
        end
      end)
      |> Enum.uniq()
    end)
  end

  defp declarations(kind),
    do:
      {kind.channels(), kind.options(), kind.models(), kind.parts(), kind.paint(), kind.targets()}

  defp models?(:any), do: true
  defp models?(list) when is_list(list) and list != [], do: Enum.all?(list, &is_atom/1)
  defp models?(_other), do: false

  defp registry(setup) do
    {:ok, document} = Layers.document([])
    %{document | layers: Map.put(document.layers, setup.name, setup.kind)}
  end

  defp design(fixture, layer) do
    fields =
      if fixture.schema,
        do: fixture.schema.fields |> Map.keys() |> Enum.map(&to_string/1),
        else: Table.names(fixture.table)

    layer = layer |> Map.put(:kind, Map.get(layer, :kind, nil)) |> Map.put_new(:data, "s")

    %{
      slots: %{"s" => %{fields: fields}},
      frames: %{"main" => fixture.model},
      layers: [layer]
    }
  end

  defp missing(setup, fixture, registry) do
    for %Channel{name: name, required: true} <- setup.kind.channels(),
        has_key?(Map.get(fixture.layer, :channels, %{}), name) do
      layer = Map.update!(fixture.layer, :channels, &drop_key(&1, name))
      expect(fixture, registry, layer, [:layers, 0, :channels, name], :required)
    end
    |> List.flatten()
  end

  defp undeclared(_setup, fixture, registry) do
    layer =
      Map.update(fixture.layer, :channels, %{"zz_undeclared" => 1}, fn channels ->
        Map.put(channels, "zz_undeclared", 1)
      end)

    expect(fixture, registry, layer, [:layers, 0, :channels, "zz_undeclared"], :any)
  end

  defp outside(setup, fixture, registry) do
    case setup.kind.models() do
      :any ->
        []

      models ->
        names = Enum.map(models, &Atom.to_string/1)

        case Enum.find(["cartesian", "polar", "geographic"], &(&1 not in names)) do
          nil ->
            []

          other ->
            fixture = %{fixture | model: Map.get(@model_nodes, other)}
            expect(fixture, registry, fixture.layer, [:layers, 0, :kind], :any)
        end
    end
  end

  defp expect(fixture, registry, layer, path, reason) do
    where = where(fixture, :default)

    case answer(fn -> Document.check(design(fixture, layer), registry: registry) end) do
      {:ok, {:error, faults}} ->
        if Enum.any?(faults, fn {at, why} -> at == path and (reason == :any or why == reason) end),
           do: [],
           else: [{:validation, {where, {:missed, path}}}]

      {:ok, {:ok, _checked}} ->
        [{:validation, {where, {:missed, path}}}]

      {:raised, raised} ->
        [{:validation, {where, {:raised, raised}}}]
    end
  end

  defp has_key?(map, name), do: Enum.any?(Map.keys(map), &(to_string(&1) == name))
  defp drop_key(map, name), do: Map.reject(map, fn {k, _v} -> to_string(k) == name end)

  # A fixture drawn over exactly its budget's rows: at most one element a row (a path a
  # series) plus its labels, and its reductions linear in the rows (×1 and ×4).
  defp budget_drawn(setup, fixture, n, where) do
    big = repeat(fixture.table, n)
    bigger = repeat(fixture.table, 4 * n)

    case drawn(setup, fixture, Theme.default(), big) do
      {:ok, drawn} ->
        count = length(keyed(drawn.group))

        over =
          if count > Table.size(big), do: [{where, {:elements, count, Table.size(big)}}], else: []

        small = work(fn -> drawn(setup, fixture, Theme.default(), big) end)
        large = work(fn -> drawn(setup, fixture, Theme.default(), bigger) end)

        linear =
          if large > 8 * small + 200_000, do: [{where, {:superlinear, small, large}}], else: []

        over ++ linear

      {:error, reason} ->
        [{where, {:draw, reason}}]
    end
  end

  defp repeat(%Table{} = table, n) do
    size = Table.size(table)

    if size == 0 do
      table
    else
      names = Table.names(table)

      columns =
        for name <- names do
          values = Macaw.Frame.Columns.read(table, name)
          {name, Table.column_type(table, name), values |> Stream.cycle() |> Enum.take(n)}
        end

      case Table.new(columns) do
        {:ok, repeated} -> repeated
        {:error, _faults} -> table
      end
    end
  end

  # The same rows as a table of several chunks.
  defp chunked(%Table{} = table) do
    size = Table.size(table)

    if size < 2 do
      table
    else
      half = div(size, 2)
      first = Table.slice(table, 0, half)
      rest = Table.slice(table, half, size - half)

      case Table.append(first, rest) do
        {:ok, joined} -> joined
        _other -> table
      end
    end
  end

  defp chunked_same(setup, fixture, where) do
    with {:ok, one} <- drawn(setup, fixture, Theme.default()),
         {:ok, many} <- drawn(setup, fixture, Theme.default(), chunked(fixture.table)) do
      if one.svg == many.svg, do: [], else: [{:columns, {where, :chunks_draw_differently}}]
    else
      _none -> []
    end
  end

  defp path_per_series?(setup, layer) do
    case setup.kind.budget(layer, 100) do
      400 -> true
      _other -> false
    end
  end

  defp series_column(table, {:field, name}), do: Macaw.Frame.Layer.Read.field(table, name)
  defp series_column(_table, _reading), do: nil

  defp series_fault(element, nil) do
    if Map.has_key?(element.attrs, "data-series"), do: {:series_without_channel, element.type}
  end

  defp series_fault(element, series) do
    with row when is_binary(row) <- Map.get(element.attrs, "data-row"),
         {i, ""} <- Integer.parse(row),
         value <- Enum.at(series, i) do
      case {value, Map.get(element.attrs, "data-series")} do
        {nil, nil} -> nil
        {nil, _given} -> {:series_on_nil, i}
        {value, given} -> if given == to_string(value), do: nil, else: {:series, i, given}
      end
    else
      _unkeyed -> nil
    end
  end

  defp variants(fixture) do
    table = fixture.table
    names = Table.names(table)

    texts =
      case Table.new(for(n <- names, do: {n, :text, List.duplicate("x", 3)})) do
        {:ok, t} -> t
        _other -> table
      end

    nils =
      case Table.new(
             for(n <- names, do: {n, Table.column_type(table, n), List.duplicate(nil, 3)})
           ) do
        {:ok, t} -> t
        _other -> table
      end

    [
      %{name: :fixture, fixture: fixture},
      %{name: :wrong_types, fixture: %{fixture | table: texts}},
      %{name: :nils, fixture: %{fixture | table: nils}},
      %{name: :empty, fixture: %{fixture | table: Table.slice(table, 0, 0)}},
      %{
        name: :single,
        fixture: %{fixture | table: Table.slice(table, 0, min(1, Table.size(table)))}
      },
      %{name: :zero_size, fixture: %{fixture | size: {0, 0}}},
      %{
        name: :bad_channels,
        fixture: %{fixture | layer: Map.put(fixture.layer, :channels, %{"x" => [1]})}
      },
      %{name: :no_channels, fixture: %{fixture | layer: Map.put(fixture.layer, :channels, %{})}}
    ]
  end

  defp calls(setup, _kind, %{fixture: fixture}) do
    case answer(fn -> prepared(setup, fixture, Theme.default()) end) do
      {:ok, {:ok, %{layer: layer, model: model, table: table}}} ->
        [
          {:validate, [fixture.layer, %{path: [:layers, 0]}]},
          {:budget, [layer, 0]},
          {:budget, [layer, 640]},
          {:legend, [layer, "color"]},
          {:scales, [layer, model]},
          {:summary, [layer, table, model]},
          {:draw, [layer, table, model]}
        ]

      _unprepared ->
        [{:validate, [fixture.layer, %{path: [:layers, 0]}]}, {:budget, [fixture.layer, 640]}]
    end
  end

  defp theme_of(fixture, :fixture), do: fixture.theme
  defp theme_of(_fixture, :dark), do: Theme.dark()
  defp theme_of(_fixture, _default), do: Theme.default()

  defp slug(name), do: name |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-")

  # -- reading a scene and its SVG --------------------------------------------------------------

  # The leaf elements of the elements group: every drawn element below the layer group,
  # labels excluded.
  defp elements(%Element{type: :group, children: children} = group) do
    if label_group?(group),
      do: [],
      else: Enum.flat_map(children, &elements/1)
  end

  defp elements(%Element{type: type}) when type in [:defs, :clip_path, :title, :desc], do: []
  defp elements(%Element{} = element), do: [element]

  defp label_group?(%Element{style: style, attrs: attrs}) do
    class = Map.get(style, :class) || Map.get(attrs, :class) || ""
    is_binary(class) and String.contains?(class, "mw-layer-labels")
  end

  defp keyed(group), do: group |> all() |> Enum.filter(&Map.has_key?(&1.attrs, "data-row"))

  defp unkeyed(%Element{children: children}) do
    # A drawn leaf that carries no row key, outside the labels; a wrapper of a keyed
    # element (an outside stroke's pair, a rule's group) counts by its keyed group.
    children
    |> Enum.flat_map(&elements/1)
    |> Enum.reject(&Map.has_key?(&1.attrs, "data-row"))
    |> Enum.reject(&(&1.type == :text))
    |> Enum.reject(fn el -> Map.get(el.attrs, "data-mw-unkeyed") == "true" end)
    |> then(fn leaves -> if keyed_groups?(children), do: [], else: leaves end)
  end

  defp keyed_groups?(children) do
    Enum.any?(children, fn
      %Element{type: :group} = g -> g |> all() |> Enum.any?(&Map.has_key?(&1.attrs, "data-row"))
      _other -> false
    end)
  end

  defp labels(group) do
    group
    |> all()
    |> Enum.filter(fn el ->
      class = Map.get(el.style, :class) || Map.get(el.attrs, :class) || ""
      el.type == :text and is_binary(class) and String.contains?(class, "mw-layer-label")
    end)
  end

  defp all(%Element{children: children} = element),
    do: [element | Enum.flat_map(children, &all/1)]

  defp all(_other), do: []

  defp tags(svg) do
    for [_whole, tag, attrs] <-
          Regex.scan(~r/<([a-zA-Z][a-zA-Z0-9:-]*)((?:\s+[^\s=>\/]+="[^"]*")*)\s*\/?>/, svg) do
      {tag, Map.new(Regex.scan(~r/([^\s=]+)="([^"]*)"/, attrs), fn [_, k, v] -> {k, v} end)}
    end
  end

  defp role?(value) do
    value in ["none", "currentColor", "transparent"] or String.starts_with?(value, "var(--mw-") or
      String.starts_with?(value, "url(#")
  end

  # The SVG with every theme role's value folded to its name: what a theme switch may change.
  defp geometry(svg),
    do:
      Regex.replace(
        ~r/var\(--mw-([a-z0-9-]+)(?:,[^()"]*(?:\([^()"]*\))?[^()"]*)?\)/,
        svg,
        "var(\\1)"
      )

  # -- running safely ----------------------------------------------------------------------------

  # A call in a process of its own, monitored: `{:ok, result}` or `{:raised, reason}`. The
  # kit observes a raise as the process's exit, and catches nothing.
  @doc false
  @spec answer((-> term())) :: {:ok, term()} | {:raised, term()}
  def answer(fun) do
    parent = self()
    tag = make_ref()
    {pid, monitor} = spawn_monitor(fn -> send(parent, {tag, fun.()}) end)

    receive do
      {^tag, result} ->
        receive do: ({:DOWN, ^monitor, :process, ^pid, _} -> :ok)
        {:ok, result}

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        {:raised, reason}
    end
  end

  # The reductions one run of `fun` spends, in a process with a heap large enough that it
  # collects nothing.
  defp work(fun) do
    parent = self()
    tag = make_ref()

    {pid, monitor} =
      :erlang.spawn_opt(
        fn ->
          {:reductions, before} = :erlang.process_info(self(), :reductions)
          fun.()
          {:reductions, after_run} = :erlang.process_info(self(), :reductions)
          send(parent, {tag, after_run - before})
        end,
        [:monitor, {:min_heap_size, 4_000_000}]
      )

    receive do
      {^tag, n} ->
        receive do: ({:DOWN, ^monitor, :process, ^pid, _} -> :ok)
        n

      {:DOWN, ^monitor, :process, ^pid, _reason} ->
        0
    end
  end

  # The fields a layer's channels place: every field channel whose role is not a raw
  # reading's.
  defp placed_fields(kind, layer) do
    roles = Map.new(kind.channels(), &{&1.name, &1.role})

    for {name, {:field, field}} <- Map.get(layer, "channels", %{}),
        Map.get(roles, name, :position) not in @raw_roles,
        uniq: true,
        do: field
  end

  defp data?({module, _f, _a}),
    do: String.starts_with?(Atom.to_string(module), "Elixir.Macaw.Data.")

  defp data?(_caller), do: false

  # The calls a run of `fun` makes to the row readers, counted.
  defp row_reads(session, fun) do
    session
    |> traced_calls(fun)
    |> Enum.reduce(Map.new(@row_reads, &{&1, 0}), fn {mfa, _args, _caller}, counts ->
      Map.update(counts, mfa, 1, &(&1 + 1))
    end)
  end

  # `fun` given a trace session of the kit's own whose patterns trace `mfas` with their
  # callers, so it never disturbs another tracer; the session is destroyed after.
  #
  # A check opens one session and traces each of its draws in it (macaw_frame#93). Setting
  # or clearing a function pattern waits for thread progress on every scheduler: about
  # 62 ms idle and 1.8 s with 64 busy processes. Opened per draw, that cost passed
  # `LayerRulesTest`'s timeout under load. A pattern only fires in the processes its
  # session traces, and each draw runs in a process of its own, so one session keeps each
  # draw's calls apart from every other's.
  defp in_session(mfas, fun) do
    session = :trace.session_create(:macaw_frame_layer_kit, self(), [])
    caller = [{:_, [], [{:message, {:caller}}]}]
    for mfa <- mfas, do: :trace.function(session, mfa, caller, [:local])
    result = fun.(session)
    :trace.session_destroy(session)
    result
  end

  # The calls a run of `fun` makes to the session's traced functions, each with its
  # arguments and caller, in order: `fun` runs in a process of its own, the only one this
  # call traces in `session`.
  defp traced_calls(session, fun) do
    parent = self()
    tag = make_ref()

    {pid, monitor} =
      spawn_monitor(fn ->
        receive do: (:go -> :ok)
        send(parent, {tag, :done, fun.()})
        receive do: (:stop -> :ok)
      end)

    :trace.process(session, pid, true, [:call])
    send(pid, :go)

    calls =
      receive do
        {^tag, :done, _result} ->
          ref = :trace.delivered(session, pid)
          receive do: ({:trace_delivered, ^pid, ^ref} -> :ok)
          traced(pid, [])

        {:DOWN, ^monitor, :process, ^pid, _reason} ->
          traced(pid, [])
      end

    send(pid, :stop)
    receive do: ({:DOWN, ^monitor, :process, ^pid, _} -> :ok)
    flush(pid)
    calls
  end

  defp traced(pid, acc) do
    receive do
      {:trace, ^pid, :call, {m, f, args}, caller} ->
        traced(pid, [{{m, f, length(args)}, args, caller} | acc])

      {:trace, ^pid, :call, {m, f, args}} ->
        traced(pid, [{{m, f, length(args)}, args, nil} | acc])
    after
      0 -> :lists.reverse(acc)
    end
  end

  defp flush(pid) do
    receive do
      {:trace, ^pid, _, _} -> flush(pid)
      {:trace, ^pid, _, _, _} -> flush(pid)
    after
      0 -> :ok
    end
  end
end
