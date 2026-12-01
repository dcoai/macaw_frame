defmodule Macaw.Frame.Legend do
  @moduledoc """
  The shared Legend (spec/01 §7, spec/13 §7.4): one legend for several Frames, for a page
  whose charts share a color mapping, so each of them can drop its own (`legend: "none"`).

  | Component | Name | Kind | Isolation |
  |---|---|---|---|
  | Legend | `"macaw.legend"` | `:content` | `:pure` |

  | Parameter | Type | Default | Bindable | Meaning |
  |---|---|---|---|---|
  | `label` | `:text` | `nil` | yes | the list's accessible name; without one, the `value` field's label from the schema |
  | `hidden` | `:category` | `nil` | yes | the value hidden, bound to the page's state of hidden values, its entry drawn not pressed |

  - **The mapping is data, not a Frame's internals.** The one slot, `"entries"`, has the
    roles `value` (`:category`), `label` (`:text`, optional) and `color` (`:term`, a column
    of colors, optional; data holds no color type). Bound to the field the Frames color by,
    whose schema declares its `values`, the entries are the declared values in order, each
    labeled by its declared name and painted its declared color (the page's, in the
    context's `colors`, else its `status` role's, as `Macaw.Frame.Fact`'s `:colors` reads
    it), else the theme's series color at its
    declared position:
    exactly what a Frame's ordinal color scale over the same field draws
    (`Macaw.Frame.Scales`, macaw_draw spec/06 §2.3). Bound to a derived source answering one row per
    entry, they are its rows' distinct values in order, labeled and painted by the
    `label` and `color` roles, a data color under the theme's 3:1 guard (spec/11 §8.2).
  - **Entries are drawn as the frame's legend draws them:** each swatch is
    `Macaw.Frame.Furniture.Legend.swatch/2` filled with `paint/4`'s answer, rendered by
    `Macaw.Draw.Render.SVG`, and a label as the axis prints a value
    (`Macaw.Draw.Axis.default_label/1`) where no name is declared.
  - **Hiding is state.** A click or Enter on an entry emits `"toggle"`, its `value` the
    entry's value and no identity (`Macaw.Component.Client.event/3`); a placement maps it
    to a state source of the hidden values, which each Frame and this Legend's `hidden`
    bind. Until multi-valued state (macaw#164) the Legend toggles one value.
  - **It renders** `<div class="mw-legend-box" id="<instance>-legend">` holding a `<ul
    class="mw-legend">` of entries, each a `<button aria-pressed>` (pressed while its value
    is shown) holding its swatch, which carries its cue (`data-mw-cue="label"`, the label
    beside it), never a color alone, and its label. It declares no hook.
  - **Its drawn states** are the contract's notices (`Macaw.Frame.Drawn.notice/3`), written
    before the list.

  **Decision: the visual check set's `:image`, `:table` and `:tab_stop` checks do not apply
  to the Legend.** The visual set (macaw_component spec/04 §4) asks a component that draws
  data for a named image, a `<table>` beside it and exactly one tab stop. The Legend draws
  no data: it is a list of controls whose every entry is already text, so an image would
  name nothing the list does not, a table would repeat the list, and §7's entries are
  buttons, one tab stop each, since moving among them by arrow keys would need a hook,
  which the Legend declares none of (§1). It runs every core check and the visual set's
  `:token` and `:svg` checks.
  """

  use Macaw.Component,
    name: "macaw.legend",
    kinds: [:content],
    assets: ["priv/static/macaw_frame/frame.css"]

  alias Macaw.Component.{Client, Context}
  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Draw.Axis
  alias Macaw.Draw.Render.SVG
  alias Macaw.Frame.{Columns, Drawn, Fact}
  alias Macaw.Frame.Furniture.Legend, as: Furniture
  alias Macaw.Base.Names
  alias Macaw.Layers.{Color, Theme}

  @svg_ns "http://www.w3.org/2000/svg"
  @slot "entries"
  @event "toggle"
  @swatch 12

  @typedoc "One entry: its value, its label and its paint, as drawn."
  @type entry :: %{value: term(), label: String.t(), paint: term()}

  @impl Macaw.Component
  def parameters do
    %{
      "label" => %{
        type: :text,
        default: nil,
        bindable: true,
        doc: "the list's accessible name; without one, the value field's label"
      },
      "hidden" => %{
        type: :category,
        default: nil,
        bindable: true,
        doc: "the value hidden, from the page's state of hidden values"
      }
    }
  end

  @impl Macaw.Component
  def declarations(settings) when is_map(settings) do
    {:ok,
     [
       slots: %{
         @slot => %{
           requires: %{
             "value" => %{type: [:category]},
             "label" => %{type: [:text], optional: true},
             "color" => %{type: [:term], optional: true}
           }
         }
       },
       events: [@event],
       reading: :glance,
       isolation: :pure
     ]}
  end

  def declarations(_settings), do: {:error, [{[], {:type, :map}}]}

  # -- entries (§7) --------------------------------------------------------------------------

  @doc """
  The entries the Legend draws for `context` over `deliveries` (spec/01 §7), in order: the
  declared values of the field bound to `value`, where its schema declares them, else the
  delivered rows' distinct values. Each is `%{value, label, paint}`, `paint` resolved
  against the context's theme in `mode` (`:css` by default, `:literal`) as the frame's
  legend paints a swatch. A context or deliveries of the wrong type is a type fault at
  its argument.
  """
  @spec entries(term(), term(), term()) :: [entry()] | {:error, [{list(), term()}, ...]}
  def entries(context, deliveries, mode \\ :css)

  def entries(%Context{} = context, deliveries, mode)
      when is_map(deliveries) and mode in [:css, :literal] do
    theme = theme(context)
    field = Context.field(context, @slot, "value") || "value"

    case declared(context, field) do
      [_ | _] = values -> declared_entries(values, context, field, theme, mode)
      nil -> row_entries(context, Map.get(deliveries, @slot), field, theme, mode)
    end
  end

  def entries(context, deliveries, mode) do
    checks = [
      {[], is_struct(context, Context), :context},
      {[1], is_map(deliveries), :map},
      {[2], mode in [:css, :literal], :mode}
    ]

    {:error, for({path, false, type} <- checks, do: {path, {:type, type}})}
  end

  defp theme(%Context{theme: %Theme{} = theme}), do: theme
  defp theme(_context), do: Theme.default()

  defp declared(%Context{schemas: schemas}, field) do
    case Map.get(schemas, @slot) do
      %Schema{} = schema -> Schema.values(schema, field)
      _none -> nil
    end
  end

  # The declared values, as a Frame's ordinal color scale over the field paints them: the
  # declared color (the page's mapping in the context's `colors`, else its status role's),
  # else the series role at the value's declared position.
  defp declared_entries(values, context, field, theme, mode) do
    schema = Map.fetch!(context.schemas, @slot)
    names = Schema.value_names(schema, field)

    colors =
      case Fact.fetch(schema, field, :colors, context.colors) do
        {:ok, colors} -> colors
        :error -> %{}
      end

    for {value, i} <- Enum.with_index(values, 1) do
      %{
        value: value,
        label: Map.get(names, value) || Axis.default_label(value),
        paint: Furniture.paint(Map.get(colors, value), i, theme, mode)
      }
    end
  end

  # A derived source's rows, one per entry: the first row of each distinct value, its label
  # and its data color (under the 3:1 guard) where those roles are bound.
  defp row_entries(context, %Delivery{} = delivery, field, theme, mode) do
    case Delivery.table(delivery) do
      {:ok, table} ->
        values = Columns.read(table, field)
        labels = read(table, Context.field(context, @slot, "label"), length(values))
        colors = read(table, Context.field(context, @slot, "color"), length(values))

        Enum.zip([values, labels, colors])
        |> Enum.reject(fn {value, _label, _color} -> value == nil end)
        |> Enum.uniq_by(fn {value, _label, _color} -> Names.category(value) end)
        |> Enum.with_index(1)
        |> Enum.map(fn {{value, label, color}, i} ->
          %{
            value: value,
            label:
              if(is_binary(label) and label != "", do: label, else: Axis.default_label(value)),
            paint: Furniture.paint(guarded(color, theme), i, theme, mode)
          }
        end)

      _no_table ->
        []
    end
  end

  defp row_entries(_context, _delivery, _field, _theme, _mode), do: []

  defp read(_table, nil, count), do: List.duplicate(nil, count)
  defp read(table, field, _count) when is_binary(field), do: Columns.read(table, field)
  defp read(_table, _many, count), do: List.duplicate(nil, count)

  # A data color reaching 3:1 against the background is itself; one under it is the
  # theme's neutral role (spec/11 §8.2), as a layer draws it.
  defp guarded(color, theme) do
    literal =
      cond do
        is_struct(color, Color) -> color
        is_binary(color) -> Color.parse(color)
        true -> nil
      end

    case literal && Theme.data_color(theme, literal) do
      nil -> color
      {:ok, _color} -> literal
      {:error, _reason} -> {:color, "neutral"}
    end
  end

  # -- render (§7) ---------------------------------------------------------------------------

  @impl Macaw.Component
  def render(_kind, %{context: %Context{} = context} = assigns) do
    settings = Map.get(assigns, :settings) || %{}
    deliveries = Map.get(assigns, :deliveries) || %{}
    state = Drawn.state(Map.get(assigns, :drawn, :live), nil)
    entries = entries(context, deliveries)
    hidden = Map.get(settings, "hidden")

    items =
      for entry <- entries do
        shown? = hidden == nil or not Names.same?(entry.value, hidden)
        wire = Client.event(context, @event, value: wire_value(entry.value))

        [
          "<li><button",
          attrs([
            {"type", "button"},
            {"class", "mw-legend-entry"},
            {"aria-pressed", to_string(shown?)} | wire
          ]),
          ">",
          swatch(entry.paint),
          "<span class=\"mw-legend-label\">",
          escape(entry.label),
          "</span></button></li>"
        ]
      end

    list =
      case items do
        [] ->
          []

        items ->
          [
            "<ul",
            attrs([{"class", "mw-legend"}, {"aria-label", label(settings, context)}]),
            ">",
            items,
            "</ul>"
          ]
      end

    notice =
      case {state, entries} do
        {:live, []} -> Drawn.notice(:no_data, context)
        _other -> Drawn.notice(state, context)
      end

    {:safe,
     [
       "<div",
       attrs([{"class", "mw-legend-box"}, {"id", Context.id(context, "legend")}]),
       ">",
       notice,
       list,
       "</div>"
     ]}
  end

  # The swatch, drawn by the frame's legend's own element and the SVG renderer, carrying
  # the label beside it as its cue.
  defp swatch(paint) do
    rect = Furniture.swatch(paint)
    rect = %{rect | attrs: Map.put(rect.attrs, "data-mw-cue", "label")}

    svg =
      case SVG.render_node(rect, []) do
        {:ok, svg} -> svg
        {:error, _faults} -> []
      end

    [
      "<svg",
      attrs([
        {"xmlns", @svg_ns},
        {"class", "mw-legend-swatch"},
        {"aria-hidden", "true"},
        {"focusable", "false"},
        {"viewBox", "0 0 #{@swatch} #{@swatch}"},
        {"width", "#{@swatch}"},
        {"height", "#{@swatch}"}
      ]),
      ">",
      svg,
      "</svg>"
    ]
  end

  # The list's accessible name: the `label` setting, else the value field's label.
  defp label(settings, context) do
    case Map.get(settings, "label") do
      label when is_binary(label) and label != "" ->
        label

      _none ->
        Context.label(context, @slot, Context.field(context, @slot, "value") || "value")
    end
  end

  # A value as the event wire carries it: an atom by its spelling.
  defp wire_value(value) when is_atom(value) and not is_boolean(value) and value != nil,
    do: Names.category(value)

  defp wire_value(value), do: value

  defp attrs(list) do
    {:safe, iodata} = Phoenix.HTML.attributes_escape(list)
    iodata
  end

  defp escape(text) do
    {:safe, iodata} = Phoenix.HTML.html_escape(text)
    iodata
  end
end
