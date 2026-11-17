defmodule Macaw.Frame.ThemeSheet do
  @moduledoc """
  The theme mode's frame side (spec/02 §17), copied from visualize's
  `Visualize.Chart.Builder.ThemeSheet` without its LiveView markup: what an editor of any
  kind needs from macaw_frame to show what a theme does to a Frame. The editor itself is
  out of scope.

  - **`samples/0`** is the fixed set a theme is judged on, each `%{id, title, design,
    rows}`: *series* (eight lines in the categorical series over axes), *status* (five
    bars in the five roles), *thermal* (cells on a sequential scale over the thermal
    ramp), *diverging* (bars either side of zero over the diverging ramp) and *axes, grid
    and text* (a titled line chart with both axes, a grid and an axis label). `rows` are
    each slot's rows.
  - **`render/2`** draws a *chrome* card of every series color and the furniture colors
    as swatches, then every sample, under the theme in `:literal` mode, so no page
    stylesheet re-points a slot under it, each over its frame's background: `{:ok,
    cards}`, each card `%{id, title, svg}`. Each sample is compiled
    (`Macaw.Frame.Document.compile/3`), its model realized over its rows, its furniture
    drawn by the model, and its marks drawn here through `Macaw.Draw` (lines and bars;
    the layer kinds draw a Frame's with #10).
  - **A theme that breaks a contract still draws**: a ramp that cannot be drawn at all,
    or an empty series, draws as the default theme's (`drawable/1`), and the contract's
    faults are answered beside the drawings, `{:ok, cards, faults}`, each `{[:ramps,
    name], {:contract, message}}` (or `:colors`, `:styles`).
  - **`vision:`** (`:normal`, `:deuteranopia`, `:protanopia`, `:tritanopia`) draws every
    card as the deficiency sees it, through `Macaw.Layers.Color.Vision` (Machado,
    Oliveira and Fernandes 2009 at severity 1.0); since the sheet is literal, every color
    drawn is simulated.
  - **`designs:`** adds a host's designs, each `%{id, title, design, rows}`, compiled
    under the theme with its own rows; one that does not compile answers its faults in
    its card, `%{id, title, svg: nil, faults}`. `registry:` is `compile/3`'s.

      iex> Enum.map(Macaw.Frame.ThemeSheet.samples(), & &1.id)
      ["series", "status", "thermal", "diverging", "axes"]
  """

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Render
  alias Macaw.Draw.Scale
  alias Macaw.Frame.{Compiled, Document, Furniture}
  alias Macaw.Frame.Document.Compile
  alias Macaw.Layers.{Color, Theme}
  alias Macaw.Layers.Color.Vision

  @size {300, 180}
  @margin %{top: 28, right: 14, bottom: 26, left: 34}
  @states ~w(good warning bad info neutral)
  @lines ~w(a b c d e f g h)
  @chrome [:background, :surface, :text, :axis, :grid]
  @visions [:normal | Vision.deficiencies()]

  @typedoc "A card of the sheet."
  @type card :: %{
          required(:id) => String.t(),
          required(:title) => String.t(),
          required(:svg) => String.t() | nil,
          optional(:faults) => [Macaw.Layers.Fault.t()]
        }

  @doc """
  The sheet of `theme` (§17): `{:ok, cards}`, the chrome card then every sample (then each
  of `designs:`), or `{:ok, cards, faults}` when the theme breaks a contract. Options:
  `vision:` (`:normal`), `designs:` (`[]`), `registry:`. A theme that is no
  `%Macaw.Layers.Theme{}` is `{:type, :theme}` at `[:theme]`, a vision of no deficiency
  `{:enum, visions}` at `[:vision]`.
  """
  @spec render(term(), keyword()) ::
          {:ok, [card()]} | {:ok, [card()], [Macaw.Layers.Fault.t(), ...]} | {:error, list()}
  def render(theme, opts \\ [])

  def render(%Theme{} = theme, opts) when is_list(opts) do
    vision = Keyword.get(opts, :vision, :normal)
    designs = Keyword.get(opts, :designs, [])

    cond do
      vision not in @visions ->
        {:error, [{[:vision], {:enum, @visions}}]}

      not is_list(designs) ->
        {:error, [{[:designs], {:type, :list}}]}

      true ->
        drawn = drawable(theme)
        registry = Keyword.get(opts, :registry, %{})

        cards =
          [chrome(drawn)] ++
            Enum.map(samples(), &card(&1, drawn, registry)) ++
            Enum.map(designs, &card(&1, drawn, registry))

        cards = Enum.map(cards, &seen(&1, vision))

        case contract_faults(theme) do
          [] -> {:ok, cards}
          faults -> {:ok, cards, faults}
        end
    end
  end

  def render(%Theme{}, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}
  def render(_theme, _opts), do: {:error, [{[:theme], {:type, :theme}}]}

  defp contract_faults(theme) do
    for {{kind, name}, message} <- Theme.violations(theme) do
      key =
        case kind do
          :ramp -> :ramps
          :color -> :colors
          :style -> :styles
        end

      {[key, name], {:contract, message}}
    end
  end

  # Every literal color of a card's drawing as the deficiency sees it.
  defp seen(%{svg: svg} = card, vision) when is_binary(svg) and vision != :normal do
    case Vision.recolor(svg, vision) do
      {:ok, recolored} -> %{card | svg: recolored}
      {:error, faults} -> Map.put(card, :faults, faults)
    end
  end

  defp seen(card, _vision), do: card

  @doc """
  The theme with every ramp it cannot draw (an anchor that resolves to no color, fewer
  than two) and an empty series replaced by the default theme's, so a sheet always draws
  while its contract's faults are answered beside it (§17).
  """
  @spec drawable(Theme.t()) :: Theme.t()
  def drawable(%Theme{} = theme) do
    default = Theme.default()

    ramps =
      Map.new(default.ramps, fn {name, anchors} ->
        own = Map.get(theme.ramps || %{}, name)
        {name, if(drawable_ramp?(theme, name, own), do: own, else: anchors)}
      end)

    series = if theme.series in [nil, []], do: default.series, else: theme.series
    %{theme | ramps: Map.merge(theme.ramps || %{}, ramps), series: series}
  end

  defp drawable_ramp?(theme, name, [_, _ | _]) do
    Enum.all?([0, 0.5, 1], &match?({:ok, _}, Theme.ramp(theme, name, &1)))
  end

  defp drawable_ramp?(_theme, _name, _anchors), do: false

  # -- the cards -------------------------------------------------------------------------------

  # Every series color, then the furniture colors, as swatches over the background.
  defp chrome(theme) do
    {w, _h} = @size
    series = Enum.with_index(theme.series)
    n = max(length(series), 1)
    chip = (w - 20) / n

    series_chips =
      for {_color, i} <- series,
          do:
            Element.rect(10 + i * chip, 30, chip - 2, 40, %{
              fill: literal(theme, {:series, i + 1})
            })

    slot_chips =
      for {slot, i} <- Enum.with_index(@chrome) do
        x = 10 + i * ((w - 20) / length(@chrome))

        [
          Element.rect(x, 90, (w - 20) / length(@chrome) - 4, 40, %{
            fill: literal(theme, slot),
            stroke: literal(theme, :axis)
          }),
          Element.text(Atom.to_string(slot), x, 145, %{fill: literal(theme, :text), font_size: 9})
        ]
      end

    title = Element.text("chrome", 10, 18, %{fill: literal(theme, :text), font_size: 11})

    %{
      id: "chrome",
      title: "chrome",
      svg: svg([background(theme), title | series_chips] ++ List.flatten(slot_chips))
    }
  end

  # One sample or host design: compiled under the theme, realized over its rows, drawn.
  defp card(%{id: id, design: design} = sample, theme, registry) do
    title = Map.get(sample, :title, id)
    rows = Map.get(sample, :rows, %{})

    with {:ok, compiled} <-
           Document.compile(design, %{theme: theme, size: @size}, registry: registry),
         {:ok, tables} <- tables(compiled.design, rows),
         {:ok, models} <- Compile.realize(compiled, tables, @size),
         {:ok, drawn} <- draw(compiled, models, rows, theme) do
      %{id: id, title: title, svg: svg([background(theme) | drawn])}
    else
      {:error, faults} -> %{id: id, title: title, svg: nil, faults: faults}
    end
  end

  defp card(other, _theme, _registry),
    do: %{id: inspect(other), title: "", svg: nil, faults: [{[:designs], {:type, :sample}}]}

  defp background(theme) do
    {w, h} = @size
    Element.rect(0, 0, w, h, %{fill: literal(theme, :background)})
  end

  defp svg(nodes) do
    {w, h} = @size

    case Render.to_string(nodes, :svg, width: w, height: h, resolve: :literal) do
      {:ok, svg} -> svg
      {:error, _faults} -> nil
    end
  end

  # Each slot's rows packed as a table, a column's type read from its first value.
  defp tables(design, rows) do
    slots = Map.get(design, :slots, %{})

    Enum.reduce_while(slots, {:ok, %{}}, fn {name, slot}, {:ok, acc} ->
      data = Map.get(rows, name, [])

      columns =
        for field <- Map.get(slot, :fields, []) do
          values = Enum.map(data, &Map.get(&1, field))
          {field, type(values), values}
        end

      case Table.new(columns) do
        {:ok, table} -> {:cont, {:ok, Map.put(acc, name, table)}}
        {:error, faults} -> {:halt, {:error, for({p, r} <- faults, do: {[:rows, name | p], r})}}
      end
    end)
  end

  defp type([v | _]) when is_number(v), do: :number
  defp type(_values), do: :category

  # The frame's furniture by its model, its marks by this sheet, in `:literal` mode.
  defp draw(%Compiled{design: design} = compiled, models, rows, theme) do
    Enum.reduce_while(models, {:ok, []}, fn {_name, model}, {:ok, acc} ->
      marks =
        for layer <- compiled.layers,
            layer.frame == model.frame,
            do: mark(layer, model, Map.get(rows, layer.slot, []), theme)

      opts = [
        theme: theme,
        mode: :literal,
        styles: Map.get(design, :styles) || %{},
        labels:
          Enum.filter(
            Map.get(design, :labels) || [],
            &(Map.get(&1, :frame) in [nil, model.frame])
          )
      ]

      case Furniture.compose(model, marks, opts) do
        {:ok, elements} ->
          m = model.margin

          {:cont,
           {:ok,
            acc ++
              [
                Element.group(elements,
                  transform: Macaw.Draw.IR.Transform.translate(m.left, m.top)
                )
              ]}}

        {:error, faults} ->
          {:halt, {:error, faults}}
      end
    end)
  end

  # A line per series, or a bar per row, through the realized scales.
  defp mark(%{kind: "line"} = layer, model, rows, theme) do
    x = scale(model, layer, "x")
    y = scale(model, layer, "y")

    rows
    |> Enum.group_by(&field(layer, "series", &1))
    |> Enum.sort_by(fn {series, _rows} -> Enum.find_index(@lines, &(&1 == series)) || 0 end)
    |> Enum.with_index()
    |> Enum.map(fn {{_series, points}, i} ->
      commands =
        points
        |> Enum.map(&{at(x, field(layer, "x", &1)), at(y, field(layer, "y", &1))})
        |> Enum.filter(fn {px, py} -> is_number(px) and is_number(py) end)
        |> Enum.with_index()
        |> Enum.map(fn {{px, py}, j} -> if j == 0, do: {:M, px, py}, else: {:L, px, py} end)

      color = stroke_color(layer, theme, i)

      Element.new(:path,
        path: %Path{commands: commands},
        style: %{fill: :none, stroke: color, stroke_width: 2}
      )
    end)
    |> then(&Element.group(&1))
  end

  defp mark(%{kind: "rect"} = layer, model, rows, theme) do
    x = scale(model, layer, "x0")
    y = scale(model, layer, "y0")
    color = scale(model, layer, "value")

    rows
    |> Enum.map(fn row ->
      {x0, x1} = span(x, field(layer, "x0", row), field(layer, "x1", row))
      {y0, y1} = span(y, field(layer, "y0", row), field(layer, "y1", row))

      fill =
        case {color, field(layer, "value", row)} do
          {nil, _value} -> literal(theme, {:series, 1})
          {scale, value} -> painted(theme, at(scale, value))
        end

      if Enum.all?([x0, x1, y0, y1], &is_number/1),
        do: Element.rect(min(x0, x1), min(y0, y1), abs(x1 - x0), abs(y1 - y0), %{fill: fill}),
        else: nil
    end)
    |> Enum.reject(&is_nil/1)
    |> then(&Element.group(&1))
  end

  defp mark(_layer, _model, _rows, _theme), do: Element.group([])

  defp scale(model, layer, channel) do
    case Map.get(layer.scales, channel) do
      name when is_binary(name) -> Map.get(model.scales, name)
      _none -> if channel == "value", do: Map.get(model.scales, "color")
    end
  end

  defp field(layer, channel, row) do
    case Map.get(layer.channels, channel) do
      name when is_binary(name) -> Map.get(row, name)
      n when is_number(n) -> n
      _none -> nil
    end
  end

  defp at(nil, _value), do: nil
  defp at(_scale, nil), do: nil

  defp at(scale, value) do
    case Scale.apply(scale, value) do
      {:error, _faults} -> nil
      result -> result
    end
  end

  # A band's edges, or a continuous interval's.
  defp span(%Scale.Band{} = band, a, b) do
    lo = at(band, a)
    hi = at(band, b)

    if is_number(lo) and is_number(hi),
      do: {lo, hi + Scale.Band.bandwidth(band)},
      else: {nil, nil}
  end

  defp span(scale, a, b), do: {at(scale, a), at(scale, b)}

  defp stroke_color(layer, theme, i) do
    if Map.has_key?(layer.channels, "series"),
      do: literal(theme, {:series, i + 1}),
      else: literal(theme, {:series, 1})
  end

  defp painted(theme, %Color{} = color), do: literal(theme, color)
  defp painted(theme, {:color, _name} = typed), do: literal(theme, typed)
  defp painted(theme, {:ramp, _name, _t} = typed), do: literal(theme, typed)
  defp painted(theme, _other), do: literal(theme, {:series, 1})

  # A theme name, slot or typed color as its literal hex.
  defp literal(_theme, %Color{} = color), do: Color.to_hex(color)

  defp literal(theme, {:color, name}), do: literal(theme, name)

  defp literal(theme, slot) do
    case Theme.resolve(theme, slot, :literal) do
      {:ok, %Color{} = color} -> Color.to_hex(color)
      _none -> "#000000"
    end
  end

  # -- the samples (§17) -------------------------------------------------------------------------

  @doc """
  The fixed samples (§17), each `%{id, title, design, rows}`: series, status, thermal,
  diverging, and axes, grid and text.
  """
  @spec samples() :: [%{id: String.t(), title: String.t(), design: map(), rows: map()}]
  def samples do
    [
      %{id: "series", title: "series", design: series(), rows: %{"s" => series_rows()}},
      %{id: "status", title: "status: the roles", design: status(), rows: %{"st" => states()}},
      %{id: "thermal", title: "thermal", design: thermal(), rows: %{"c" => cells()}},
      %{id: "diverging", title: "diverging", design: diverging(), rows: %{"d" => deviations()}},
      %{id: "axes", title: "axes, grid and text", design: axes(), rows: %{"r" => readings()}}
    ]
  end

  defp frame(scales, axes),
    do: %{
      "main" => %{
        kind: "cartesian",
        margin: @margin,
        background: {:color, "background"},
        scales: scales,
        axes: axes
      }
    }

  defp series do
    %{
      meta: %{name: "Series"},
      slots: %{"s" => %{fields: ["x", "y", "series"]}},
      styles: %{"line" => %{stroke: %{width: 2}}},
      frames:
        frame(
          %{
            "x" => %{kind: :linear},
            "y" => %{kind: :linear, domain: [0, :auto]},
            "color" => %{kind: :ordinal, domain: @lines}
          },
          [%{scale: "x", side: :bottom, ticks: 4}, %{scale: "y", side: :left, ticks: 3}]
        ),
      layers: [
        %{
          kind: "line",
          data: "s",
          channels: %{"x" => "x", "y" => "y", "series" => "series"},
          style: "line"
        }
      ]
    }
  end

  defp series_rows do
    for {s, i} <- Enum.with_index(@lines), x <- 0..8 do
      %{"series" => s, "x" => x, "y" => Float.round(2 + i + :math.sin(x / 2 + i), 3)}
    end
  end

  defp status do
    %{
      meta: %{name: "Status"},
      slots: %{"st" => %{fields: ["state", "n"]}},
      frames:
        frame(
          %{
            "x" => %{kind: :band, padding: 0.2},
            "y" => %{kind: :linear, domain: [0, :auto]},
            "color" => %{
              kind: :ordinal,
              domain: @states,
              range: Enum.map(@states, &{:color, &1})
            }
          },
          [%{scale: "x", side: :bottom}, %{scale: "y", side: :left, ticks: 3}]
        ),
      layers: [
        %{
          kind: "rect",
          data: "st",
          channels: %{
            "x0" => "state",
            "x1" => "state",
            "y0" => 0,
            "y1" => "n",
            "value" => "state"
          }
        }
      ]
    }
  end

  defp states, do: Enum.zip_with(@states, [9, 5, 2, 6, 4], &%{"state" => &1, "n" => &2})

  defp thermal do
    %{
      meta: %{name: "Thermal"},
      slots: %{"c" => %{fields: ["x", "x1", "y", "t"]}},
      frames:
        frame(
          %{
            "x" => %{kind: :linear, domain: [0, 12]},
            "y" => %{kind: :band, domain: ~w(north east south west)},
            "color" => %{kind: :sequential, domain: [-10, 30], range: {:ramp, "thermal"}}
          },
          [%{scale: "x", side: :bottom, ticks: 4}, %{scale: "y", side: :left}]
        ),
      layers: [
        %{
          kind: "rect",
          data: "c",
          channels: %{"x0" => "x", "x1" => "x1", "y0" => "y", "y1" => "y", "value" => "t"}
        }
      ]
    }
  end

  defp cells do
    for {y, j} <- Enum.with_index(~w(north east south west)), x <- 0..11 do
      %{
        "x" => x,
        "x1" => x + 1,
        "y" => y,
        "t" => Float.round(-10 + 40 * (x / 11) * (0.55 + j * 0.15), 2)
      }
    end
  end

  defp diverging do
    %{
      meta: %{name: "Diverging"},
      slots: %{"d" => %{fields: ["k", "v"]}},
      frames:
        frame(
          %{
            "x" => %{kind: :band, padding: 0.1},
            "y" => %{kind: :linear, domain: [-5, 5]},
            "color" => %{kind: :diverging, domain: [-5, 0, 5], range: {:ramp, "diverging"}}
          },
          [%{scale: "y", side: :left, ticks: 3}]
        ),
      layers: [
        %{
          kind: "rect",
          data: "d",
          channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "v", "value" => "v"}
        }
      ]
    }
  end

  defp deviations, do: for(k <- 0..10, do: %{"k" => Integer.to_string(k), "v" => k - 5})

  defp axes do
    %{
      meta: %{name: "Axes, grid and text"},
      slots: %{"r" => %{fields: ["t", "v"]}},
      styles: %{"line" => %{stroke: %{color: {:color, "series_1"}, width: 2}}},
      frames:
        frame(
          %{"t" => %{kind: :linear}, "v" => %{kind: :linear, domain: [0, :auto], nice: true}},
          [
            %{scale: "t", side: :bottom, ticks: 4},
            %{scale: "v", side: :left, ticks: 4, grid: true}
          ]
        ),
      labels: [%{anchor: :title, text: "Readings"}, %{anchor: {:axis, "t"}, text: "hour"}],
      layers: [
        %{
          kind: "line",
          data: "r",
          channels: %{"x" => "t", "y" => "v"},
          scales: %{"x" => "t", "y" => "v"},
          style: "line"
        }
      ]
    }
  end

  defp readings,
    do: for(t <- 0..12, do: %{"t" => t, "v" => Float.round(40 + 25 * :math.sin(t / 2.5), 2)})
end
