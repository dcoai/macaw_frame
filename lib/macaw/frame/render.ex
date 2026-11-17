defmodule Macaw.Frame.Render do
  @moduledoc """
  The Frame's render per mode (spec/01 §3.7, §4; spec/10 §2.6, §3.6), copied from
  visualize's `Visualize.Components.Chart` markup and `Visualize.Backend.Hybrid`'s
  layering, without the hybrid's inline-styled container.

  `render(assigns, module)` writes `assigns.value`'s held drawing in
  `assigns.context.mode` under the drawn state, one root element holding the drawing, its
  drawn state's notice and its accessible text (§4.1):

  ```html
  <div class="mw-frame" id="<instance>-frame" data-mw-token="…" …client attributes…>
    <!-- a drawn state other than live: its notice, a banner before the drawing -->
    <div class="mw-frame-drawing" id="<instance>-drawing" tabindex="0">
      <svg role="img" aria-label="…" aria-describedby="<instance>-summary" data-mw-token="…">…</svg>
    </div>
    <p class="mw-frame-summary" id="<instance>-summary">…</p>
    <table class="mw-frame-table mw-frame-hidden" id="<instance>-table-1">…</table>
  </div>
  ```

  - **The client attributes** (`Macaw.Component.Client.attributes/2`) are on the root in
    the modes that allow hooks, so every hook inside reads its announcements, local keys,
    instance and events from the nearest element carrying them.
  - **The drawing is one tab stop**: the drawing element, the hooks' keyboard element,
    takes focus where the mode allows hooks; the SVG inside it is not focusable. A hook
    this Frame's module declares in `hooks:` (spec/10 §7) is written as its `phx-hook`;
    one it does not declare is never named, so a page never mounts a hook it was not
    given. The hook files and their declaration are proposal #12's: until they land, the
    hook elements carry their cheap attributes and no `phx-hook`.
  - **Ids come from `Macaw.Component.Context.id/2`**, so two Frames on a page share none
    and one Frame's are stable across renders.
  - **Nothing inline:** no `style` attribute, no `<style>` element, no script. Every class
    written has its rule in the static stylesheet, `priv/static/macaw_frame/frame.css`
    (`stylesheet/0`), declared in the Frame's `assets:`; the motion classes are the
    generated sheet's, declared in `stylesheets` (spec/10 §3.6, §5).

  **The four modes** (§4.2): `:live` and `:socketless` write the client attributes, the
  tab stop and the token (`data-mw-token`, on the root and on the image the visual check
  set reads it from); `:neutral` and `:print` write none of them, no hook element, no
  event wire and no token, so the SVG alone is drawn, in the context's theme and size.
  **Every layer is SVG in every mode in this step** (spec/10 §2.6): a frame whose layers
  are all SVG is one `<svg>` and has no layer container; the canvas layers and the choice
  of target are proposal #12's.

  **Drawn states** (§4.3) are `Macaw.Frame.Drawn`'s: the higher of the assigned state and
  the value's own; its notice a banner before a held drawing, in the drawing's place with
  none.

  **The accessible text** is the summary the image is described by, then one data table
  per drawn data layer, beside the image and visually hidden (spec/11 §4): a caption (the
  drawing's name, `: <slot>` with several tables, `(the first n of m rows)` when cut
  short), a header row of `<th scope="col">` named by the schema's labels, and a row per
  row, at most 1,000. This is a minimal stand-in for `Macaw.Frame.Summary` and its
  table (proposal #11's fourth work item, spec/11 §2, §4), which replaces it.

  A render computes nothing a transition could have: no data step, no realization and no
  compilation; it writes the drawing's SVG as the value holds it, and reads only the held
  tables' visible columns for the data table. Two renders of equal assigns are byte for
  byte equal.
  """

  alias Macaw.Component.{Client, Context, Mode}
  alias Macaw.Frame.{Columns, Drawn, Value}

  @svg_ns "http://www.w3.org/2000/svg"
  @limit 1000
  @columns ~w(series x x0 x1 y y0 y1 angle r start end inner outer value median)
  @positions ~w(x x0 x1 y y0 y1)
  @stylesheet "priv/static/macaw_frame/frame.css"

  @doc "The Frame's static stylesheet in this package, relative to its root (spec/10 §3.6)."
  @spec stylesheet() :: String.t()
  def stylesheet, do: @stylesheet

  @doc """
  The Frame's markup for `assigns` (`Macaw.Component.Assigns`: `context`, `settings`,
  `declarations`, `drawn` and `value`), as the Frame `module` renders it (§4): the hooks
  it writes are those `module` declares.
  """
  @spec render(map(), module()) :: Phoenix.HTML.safe()
  def render(assigns, module \\ Macaw.Frame)

  def render(%{context: %Context{} = context} = assigns, module) do
    value = if is_struct(Map.get(assigns, :value), Value), do: assigns.value, else: %Value{}
    hooked? = Mode.allows?(context.mode, :hooks)
    tokened? = Mode.allows?(context.mode, :tokens) and value.token != nil
    state = Drawn.state(Map.get(assigns, :drawn, :live), value)
    title = title(assigns, value)
    summary_id = Context.id(context, "summary")
    token = if tokened?, do: [{"data-mw-token", value.token}], else: []

    root =
      [{"class", "mw-frame"}, {"id", Context.id(context, "frame")}] ++
        token ++ client(assigns, context, hooked?)

    notice = Drawn.notice(state, context)

    body =
      case value.drawing do
        %{svg: svg, size: {w, h}} ->
          image = [
            {"xmlns", @svg_ns},
            {"class", "mw-frame-svg"},
            {"role", "img"},
            {"aria-label", title},
            {"aria-describedby", summary_id},
            {"viewBox", "0 0 #{number(w)} #{number(h)}"},
            {"width", number(w)},
            {"height", number(h)}
          ]

          drawing =
            [{"class", "mw-frame-drawing"}, {"id", Context.id(context, "drawing")}] ++
              if(hooked?, do: [{"tabindex", "0"}] ++ hook(module, "FrameKeyboard"), else: [])

          [
            notice,
            "<div",
            attrs(drawing),
            "><svg",
            attrs(image ++ token),
            ">",
            svg,
            "</svg></div>"
          ]

        _none ->
          [notice]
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
       "</p>",
       tables(value, context, title),
       "</div>"
     ]}
  end

  defp client(%{declarations: %Macaw.Component.Declarations{} = declarations}, context, true),
    do: Client.attributes(declarations, context)

  defp client(_assigns, _context, _hooked?), do: []

  @doc """
  The hooks `module` declares (spec/10 §7): their names, sorted; `[]` for a module that
  is no component or declares none.
  """
  @spec hooks(module()) :: [String.t()]
  def hooks(module) do
    case Macaw.Component.info(module) do
      {:ok, %{hooks: hooks}} when is_map(hooks) -> hooks |> Map.keys() |> Enum.sort()
      _none -> []
    end
  end

  defp hook(module, name),
    do: if(name in hooks(module), do: [{"phx-hook", name}], else: [])

  # -- the accessible name (spec/11 §3) -------------------------------------------------------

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

  # -- the data table (spec/11 §4, a stand-in for Macaw.Frame.Summary.table/2) ---------------

  defp tables(%Value{drawing: %{layers: layers}, compiled: %{} = compiled}, context, title) do
    tabled =
      for %{slot: slot, kind: kind, index: index, table: table} <- layers,
          is_binary(slot) and kind != "tiles",
          compiled_layer = Enum.find(compiled.layers, &(&1.index == index)),
          columns = columns(compiled_layer, table, projected?(compiled, compiled_layer)),
          columns != [],
          do: {slot, table, columns}

    several? = length(tabled) > 1

    tabled
    |> Enum.with_index(1)
    |> Enum.map(fn {{slot, table, columns}, n} ->
      table(context, {slot, table, columns}, caption(title, slot, several?), n)
    end)
  end

  defp tables(_value, _context, _title), do: []

  # Whether a layer's frame places its positions through a projection: a geographic
  # frame's `x` and `y` are a longitude and a latitude, read through no scale.
  defp projected?(_compiled, nil), do: false

  defp projected?(compiled, layer) do
    match?(%{module: Macaw.Frame.Coordinates.Geographic}, Map.get(compiled.models, layer.frame))
  end

  # The fields a layer's table shows: its label's holes are the summary's (spec/11 §4), so
  # here its channels' fields in the table's order, a channel only when it reads through a
  # scale (or a geographic frame's projection) or is a series.
  defp columns(nil, _table, _projected?), do: []

  defp columns(layer, table, projected?) do
    for channel <- @columns,
        field = Map.get(layer.channels, channel),
        is_binary(field),
        channel == "series" or Map.get(layer.scales, channel) not in [nil, :pixels] or
          (projected? and channel in @positions),
        Columns.type(table, field) != nil,
        uniq: true,
        do: field
  end

  defp caption(title, slot, true), do: "#{title}: #{slot}"
  defp caption(title, _slot, false), do: title

  defp table(context, {slot, table, columns}, caption, n) do
    count = Macaw.Data.Table.size(table)
    shown = min(count, @limit)

    caption =
      if shown < count, do: "#{caption} (the first #{shown} of #{count} rows)", else: caption

    read = Enum.map(columns, &Columns.read(table, &1, window: {0, shown}))
    bound = Map.get(context.bindings, slot, %{})

    headers =
      for field <- columns do
        source =
          case Map.get(bound, field) do
            name when is_binary(name) -> name
            _other -> field
          end

        ["<th scope=\"col\">", escape(Context.label(context, slot, source)), "</th>"]
      end

    rows =
      read
      |> Enum.zip()
      |> Enum.map(fn row ->
        ["<tr>", Enum.map(Tuple.to_list(row), &["<td>", escape(cell(&1)), "</td>"]), "</tr>"]
      end)

    [
      "<table class=\"mw-frame-table mw-frame-hidden\" id=\"",
      Context.id(context, "table-#{n}"),
      "\"><caption>",
      escape(caption),
      "</caption><thead><tr>",
      headers,
      "</tr></thead><tbody>",
      rows,
      "</tbody></table>"
    ]
  end

  defp cell(nil), do: ""
  defp cell(%DateTime{} = time), do: DateTime.to_iso8601(time)
  defp cell(%Date{} = date), do: Date.to_iso8601(date)
  defp cell(%NaiveDateTime{} = time), do: NaiveDateTime.to_iso8601(time)
  defp cell(v) when is_float(v), do: number(v)
  defp cell(v) when is_binary(v) or is_integer(v) or is_atom(v), do: to_string(v)
  defp cell(_v), do: ""

  # -- writing --------------------------------------------------------------------------------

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
