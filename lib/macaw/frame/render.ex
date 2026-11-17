defmodule Macaw.Frame.Render do
  @moduledoc """
  The Frame's render per mode (spec/01 §3.7, §4; spec/10 §2.6, §3.6), copied from
  visualize's `Visualize.Components.Chart` markup and `Visualize.Backend.Hybrid`.

  `render(assigns)` writes `assigns.value`'s held drawing in `assigns.context.mode` under
  the drawn state: one root element holding, in order, its drawing, its drawn state's
  notice and its accessible text (§4.1):

  - **the root** `<div class="mw-frame">`, its id from `Context.id/2`, carrying the client
    attributes (`Macaw.Component.Client.attributes/2`) and the drawn token
    (`data-mw-token`) where the mode allows hooks and tokens (`:live`, `:socketless`);
  - **the drawing**, `<div class="mw-frame-drawing">`, the one tab stop where the mode
    allows hooks, holding one `<svg role="img">` named by the title and described by the
    summary; every layer is SVG in this step, in every mode;
  - **the drawn state** (§4.3), `Macaw.Component.Drawn.pick/1` of the assigned state and
    the value's own: its notice stands before a held drawing as a banner, and in the
    drawing's place when none is held; `:live` draws none;
  - **the accessible text**: the summary the image is described by.

  It computes nothing a transition could have: the SVG is the one the value's drawing
  holds, so two renders of equal assigns are byte for byte equal. Nothing is inline: no
  `style` attribute, no `<style>` element, no script.
  """

  alias Macaw.Component.{Client, Context, Drawn, Mode}
  alias Macaw.Frame.Value

  @svg_ns "http://www.w3.org/2000/svg"

  @doc """
  The Frame's markup for `assigns` (`Macaw.Component.Assigns`): `context`, `settings`,
  `declarations`, `drawn` and `value` (§4).
  """
  @spec render(map()) :: Phoenix.HTML.safe()
  def render(%{context: %Context{} = context, value: value} = assigns) do
    value = if is_struct(value, Value), do: value, else: %Value{}
    mode = context.mode
    hooked? = Mode.allows?(mode, :hooks)
    tokened? = Mode.allows?(mode, :tokens) and value.token != nil
    state = Drawn.pick([Map.get(assigns, :drawn, :live), Value.drawn(value)])
    drawing = value.drawing
    title = title(assigns, value)
    summary_id = Context.id(context, "summary")

    root =
      [class: "mw-frame", id: Context.id(context, "frame")] ++
        if(tokened?, do: ["data-mw-token": value.token], else: []) ++
        client(assigns, context, hooked?)

    {:safe, notice} = Drawn.render(state, context)

    body =
      case drawing do
        nil ->
          [notice]

        %{svg: svg, size: {w, h}} ->
          svg_attrs =
            [
              xmlns: @svg_ns,
              class: "mw-frame-svg",
              role: "img",
              "aria-label": title,
              "aria-describedby": summary_id,
              viewBox: "0 0 #{number(w)} #{number(h)}",
              width: number(w),
              height: number(h)
            ] ++ if(tokened?, do: ["data-mw-token": value.token], else: [])

          drawing_attrs =
            [class: "mw-frame-drawing", id: Context.id(context, "drawing")] ++
              if(hooked?, do: [tabindex: "0"], else: [])

          [
            notice,
            "<div",
            attrs(drawing_attrs),
            "><svg",
            attrs(svg_attrs),
            ">",
            svg,
            "</svg></div>"
          ]
      end

    {:safe,
     [
       "<div",
       attrs(root),
       ">",
       body,
       "<p class=\"mw-frame-summary\" id=\"",
       summary_id,
       "\">",
       escape(summary(assigns, value, title)),
       "</p></div>"
     ]}
  end

  defp client(%{declarations: %Macaw.Component.Declarations{} = declarations}, context, true),
    do: Client.attributes(declarations, context)

  defp client(_assigns, _context, _hooked?), do: []

  @doc """
  The drawing's accessible name (spec/11 §3): the `title` setting, else the document's
  title label, else its name, else `"Chart"`.
  """
  @spec title(map(), Value.t()) :: String.t()
  def title(assigns, %Value{} = value) do
    settings = Map.merge(Map.get(assigns, :settings) || %{}, value.settings)

    case Map.get(settings, "title") do
      title when is_binary(title) and title != "" -> title
      _none -> document_title(value)
    end
  end

  defp document_title(%Value{compiled: %{design: design}}) do
    labels = Map.get(design, :labels) || []

    case Enum.find(labels, &(Map.get(&1, :anchor) == :title)) do
      %{text: text} when is_binary(text) and text != "" ->
        text

      _none ->
        case get_in(design, [Access.key(:meta, %{}), Access.key(:name)]) do
          name when is_binary(name) and name != "" -> name
          _none -> "Chart"
        end
    end
  end

  defp document_title(_value), do: "Chart"

  defp summary(assigns, value, title) do
    settings = Map.merge(Map.get(assigns, :settings) || %{}, value.settings)

    case Map.get(settings, "description") do
      text when is_binary(text) and text != "" ->
        text

      _none ->
        layers = if value.drawing, do: length(value.drawing.layers), else: 0
        "#{title}: #{layers} #{if layers == 1, do: "layer", else: "layers"} drawn."
    end
  end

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
