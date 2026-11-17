defmodule Macaw.Frame.Sparkline do
  @moduledoc """
  The Sparkline (spec/01 §6): a minimal Frame with no furniture, for a table cell, a stat
  or a line of prose. One data layer over one slot, no axes, no legend, no labels, no
  hooks, drawn as phrasing content.

  | Component | Name | Kind | Isolation |
  |---|---|---|---|
  | Sparkline | `"macaw.sparkline"` | `:content` | `:pure` |

  | Parameter | Type | Default | Bindable | Meaning |
  |---|---|---|---|---|
  | `kind` | `:category`, `"line"`, `"area"`, `"bar"` | `"line"` | no | the layer kind drawn |
  | `label` | `:text` | `nil` | yes | the accessible name; without one, the `y` field's label from the schema |
  | `mark` | `:category`, `"none"`, `"last"`, `"extremes"` | `"last"` | no | whether the last reading, or the least and greatest, carry a point |
  | `design` | `{:document, Macaw.Frame.Document}` | `nil` | no | a frame document to draw instead, its furniture stripped |

  - **Its one slot**, `"values"`, has the roles `x` (`:time` or `:number`, `window:
    true`, so an unbound `x` reads the source's window field) and `y` (`:number`). With a
    `design`, its slots are the document's, and every axis, legend, label and frame label
    is dropped before compilation (`strip/1`), so it never draws furniture.
  - **It is `:pure`**: it renders in the page's process from its settings and its
    delivery and holds no value. Its render compiles its document, through the Frame's
    registry, and draws the delivery as the Frame's value would (`Macaw.Frame.Value`), so
    every layer reads its channels through the cell's bindings.
  - **It renders** `<span class="mw-sparkline" id="<instance>-spark">` holding an `<svg
    role="img" aria-label="…">` at the context's size, described by a visually hidden
    sentence: the label, then the first and last readings and the least and greatest, in
    the field's unit (spec/11).
  - **Its budget is its pixels:** `budget("values", settings, {w, _h})` is `4 × ceil(w)`
    for a line or an area and `ceil(w / 2)` for bars (spec/05 §2); with a design, the
    Frame's budget of the stripped document.
  - **It writes no state, shares no key and emits no event**: it declares no write, no
    local key, no event, no announcement and no observation.
  - **Its drawn states** are the contract's notices, written in a `<span>`
    (`Macaw.Frame.Drawn.notice/3`), so they stay phrasing content.
  - **The token** (`data-mw-token`, `:live` and `:socketless`) is the drawing's, the
    Frame's content-addressed digest (spec/01 §4.4).

  **Decision: the visual check set's `:table` and `:tab_stop` checks do not apply to the
  Sparkline.** The visual set (macaw_component spec/04 §4) asks a component that draws
  data for a `<table>` beside its image and exactly one tab stop. Both contradict §6: a
  `<table>` is not phrasing content, so inside a paragraph of prose the HTML parser closes
  the paragraph at the table's start tag and the Sparkline breaks the line it sits in; and
  a tab stop on an image that is read, not operated, adds a stop with nothing to operate
  to every line holding one. Its data reaches assistive technology through the sentence
  its image is described by. The Sparkline runs every core check and the visual set's
  `:image`, `:token` and `:svg` checks; the two others stand out until macaw_component
  gives phrasing content its own rule.
  """

  use Macaw.Component,
    name: "macaw.sparkline",
    kinds: [:content],
    assets: ["priv/static/macaw_frame/frame.css"]

  alias Macaw.Component.{Context, Mode}
  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.{Columns, Drawn, Value}

  @svg_ns "http://www.w3.org/2000/svg"
  @slot "values"
  @margin 3

  @impl Macaw.Component
  def parameters do
    %{
      "kind" => %{
        type: :category,
        values: ["line", "area", "bar"],
        default: "line",
        doc: "the layer kind drawn"
      },
      "label" => %{
        type: :text,
        default: nil,
        bindable: true,
        doc: "the accessible name; without one, the y field's label"
      },
      "mark" => %{
        type: :category,
        values: ["none", "last", "extremes"],
        default: "last",
        doc: "whether the last reading, or the least and greatest, carry a point"
      },
      "design" => %{
        type: {:document, Macaw.Frame.Document},
        default: nil,
        doc: "a frame document to draw instead, its furniture stripped"
      }
    }
  end

  @impl Macaw.Component
  def declarations(%{"design" => design} = settings)
      when is_map(design) and not is_struct(design) do
    case Macaw.Frame.Declarations.of(
           %{settings | "design" => strip(design)},
           Macaw.Frame.__registry__()
         ) do
      {:ok, declared} ->
        {:ok,
         [
           slots: Keyword.fetch!(declared, :slots),
           reading: :glance,
           stylesheets: Keyword.get(declared, :stylesheets, []),
           isolation: :pure
         ]}

      {:error, faults} ->
        {:error, faults}
    end
  end

  def declarations(settings) when is_map(settings) do
    {:ok,
     [
       slots: %{
         @slot => %{
           requires: %{
             "x" => %{type: [:time, :number], window: true},
             "y" => %{type: [:number]}
           }
         }
       },
       reading: :glance,
       isolation: :pure
     ]}
  end

  def declarations(_settings), do: {:error, [{[], {:type, :map}}]}

  @impl Macaw.Component
  def budget(slot, %{"design" => design} = settings, size)
      when is_map(design) and not is_struct(design),
      do:
        Macaw.Frame.Budget.budget(
          slot,
          %{settings | "design" => strip(design)},
          size,
          Macaw.Frame.__registry__()
        )

  def budget(@slot, settings, {w, _h}) when is_map(settings) and is_number(w) and w > 0 do
    width = ceil(w)

    case Map.get(settings, "kind", "line") do
      "bar" -> div(width + 1, 2)
      _line_or_area -> 4 * width
    end
  end

  def budget(_slot, _settings, _size), do: nil

  @doc """
  A frame document with its furniture stripped (§6): every frame's axes, legend, label
  and title, and the document's labels, dropped, and every frame's margin, the room its
  furniture took, the Sparkline's own few pixels.
  """
  @spec strip(map()) :: map()
  def strip(design) when is_map(design) do
    frames =
      design
      |> Map.get(:frames, %{})
      |> then(&if(is_map(&1), do: &1, else: %{}))
      |> Map.new(fn
        {name, %{} = frame} ->
          {name,
           frame
           |> Map.drop([:axes, :legend, :label, :title])
           |> Map.put(:margin, %{top: @margin, right: @margin, bottom: @margin, left: @margin})}

        other ->
          other
      end)

    design |> Map.put(:frames, frames) |> Map.put(:labels, [])
  end

  # -- render (§6) ---------------------------------------------------------------------------

  @impl Macaw.Component
  def render(_kind, %{context: %Context{} = context} = assigns) do
    settings = Map.get(assigns, :settings) || %{}
    deliveries = Map.get(assigns, :deliveries) || %{}
    value = value(settings, context, deliveries)
    state = Drawn.state(Map.get(assigns, :drawn, :live), value)
    tokened? = Mode.allows?(context.mode, :tokens) and value.token != nil
    token = if tokened?, do: [{"data-mw-token", value.token}], else: []
    text_id = Context.id(context, "spark-text")
    label = label(settings, context, value)
    notice = Drawn.notice(state, context, :phrasing)

    body =
      case value.drawing do
        %{svg: svg, size: {w, h}} ->
          image =
            [
              {"xmlns", @svg_ns},
              {"class", "mw-sparkline-svg"},
              {"role", "img"},
              {"aria-label", label},
              {"aria-describedby", text_id},
              {"viewBox", "0 0 #{number(w)} #{number(h)}"},
              {"width", number(w)},
              {"height", number(h)}
            ] ++ token

          [notice, "<svg", attrs(image), ">", svg, "</svg>"]

        _none ->
          [notice]
      end

    root = [{"class", "mw-sparkline"}, {"id", Context.id(context, "spark")}] ++ token

    {:safe,
     [
       "<span",
       attrs(root),
       ">",
       body,
       "<span class=\"mw-frame-hidden\" id=\"",
       text_id,
       "\">",
       escape(sentence(label, value, context)),
       "</span></span>"
     ]}
  end

  # The drawing of the settings' document over the deliveries, as the Frame's value draws.
  defp value(settings, context, deliveries) do
    design = document(settings, context, deliveries)
    value = Value.init(%{"design" => design}, context, registry: Macaw.Frame.__registry__())

    deliveries
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce(value, fn
      {slot, %Delivery{} = delivery}, value when is_binary(slot) ->
        Value.delivery(value, slot, delivery)

      _other, value ->
        value
    end)
  end

  defp document(%{"design" => design}, _context, _deliveries)
       when is_map(design) and not is_struct(design),
       do: strip(design)

  defp document(settings, context, deliveries) do
    kind = Map.get(settings, "kind", "line")
    x = if x_type(context, deliveries) == :time, do: :time, else: :linear

    x_scale = if kind == "bar", do: %{kind: :band, domain: :auto, padding: 0.2}, else: %{kind: x}
    y_scale = if kind == "line", do: %{kind: :linear}, else: %{kind: :linear, domain: [0, :auto]}

    layer =
      case kind do
        "bar" ->
          %{
            kind: "rect",
            data: @slot,
            channels: %{"x0" => "x", "x1" => "x", "y0" => 0, "y1" => "y"}
          }

        kind ->
          %{kind: kind, data: @slot, channels: %{"x" => "x", "y" => "y"}}
      end

    %{
      meta: %{name: "sparkline"},
      slots: %{@slot => %{fields: ["x", "y"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: @margin, right: @margin, bottom: @margin, left: @margin},
          scales: %{"x" => x_scale, "y" => y_scale}
        }
      },
      layers: [layer | marks(Map.get(settings, "mark", "last"))],
      labels: []
    }
  end

  defp marks("last"), do: [mark([%{op: "take", n: 1}])]

  defp marks("extremes"),
    do: [
      mark([%{op: "sort", field: "y"}, %{op: "take", n: 1, side: :start}]),
      mark([%{op: "sort", field: "y"}, %{op: "take", n: 1}])
    ]

  defp marks(_none), do: []

  defp mark(steps),
    do: %{
      kind: "circle",
      data: %{slot: @slot, steps: steps},
      channels: %{"x" => "x", "y" => "y"}
    }

  # The x role's type: the schema's for its bound field, else the delivered column's.
  defp x_type(context, deliveries) do
    field = Context.field(context, @slot, "x") || "x"

    with %Schema{} = schema <- Map.get(context.schemas, @slot),
         {:ok, type} <- Schema.fetch(schema, field, :type) do
      type
    else
      _none ->
        with %Delivery{} = delivery <- Map.get(deliveries, @slot),
             {:ok, table} <- Delivery.table(delivery) do
          Columns.type(table, field)
        else
          _none -> nil
        end
    end
  end

  # The accessible name (§6): the `label` setting, else the label of the field the first
  # layer reads as its value (`y`, a bar's `y1`), from its slot's schema.
  defp label(settings, context, value) do
    case Map.get(settings, "label") do
      label when is_binary(label) and label != "" ->
        label

      _none ->
        {slot, role} = reading(value)
        Context.label(context, slot, Context.field(context, slot, role) || role)
    end
  end

  # The slot and role of the first drawn layer's value reading.
  defp reading(%Value{drawing: %{layers: [first | _]}}) do
    channels = Map.get(first.layer, "channels") || %{}
    readings = for key <- ["y", "y1"], do: field(Map.get(channels, key))
    {first.slot, Enum.find(readings, "y", &is_binary/1)}
  end

  defp reading(_value), do: {@slot, "y"}

  defp field({:field, field}) when is_binary(field), do: field
  defp field(field) when is_binary(field), do: field
  defp field(_reading), do: nil

  # The sentence the image is described by (§6): the label, then the first and last
  # readings and the least and greatest, in the field's unit.
  defp sentence(label, %Value{drawing: %{layers: [first | _]}} = value, context) do
    {slot, role} = reading(value)
    unit = Context.unit(context, slot, Context.field(context, slot, role) || role)
    readings = first.table |> Columns.read(role) |> Enum.filter(&is_number/1)

    case readings do
      [] ->
        "#{label}: no readings."

      readings ->
        write = &reading(&1, unit)

        "#{label}: from #{write.(hd(readings))} to #{write.(List.last(readings))}; " <>
          "least #{write.(Enum.min(readings))}, greatest #{write.(Enum.max(readings))}."
    end
  end

  defp sentence(label, _value, _context), do: "#{label}: no readings."

  defp reading(n, nil), do: number(n)
  defp reading(n, unit), do: "#{number(n)} #{unit}"

  defp attrs(list) do
    {:safe, iodata} = Phoenix.HTML.attributes_escape(list)
    iodata
  end

  defp escape(text) do
    {:safe, iodata} = Phoenix.HTML.html_escape(text)
    iodata
  end

  defp number(n) when is_integer(n), do: Integer.to_string(n)
  defp number(n) when is_float(n) and n == trunc(n), do: Integer.to_string(trunc(n))
  defp number(n), do: :erlang.float_to_binary(n * 1.0, [:compact, decimals: 4])
end
