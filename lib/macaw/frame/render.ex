defmodule Macaw.Frame.Render do
  @moduledoc """
  The Frame's render per mode (spec/01 §3.7, §4; spec/10 §2.6, §3.6; spec/11 §1, §3, §4),
  copied from visualize's `Visualize.Components.Chart` markup and `Visualize.Backend.Hybrid`'s
  layering, without the hybrid's inline-styled container.

  `render(assigns, module, opts)` writes `assigns.value`'s held drawing in
  `assigns.context.mode` under the drawn state, one root element holding the drawing, its
  drawn state's notice and its accessible text (§4.1):

  ```html
  <div class="mw-frame" id="<instance>-frame" data-mw-token="…" …client attributes…>
    <!-- a drawn state other than live: its notice, a banner before the drawing -->
    <div class="mw-frame-drawing" id="<instance>-drawing" tabindex="0" role="group" aria-label="…">
      <svg role="img" aria-label="<name>" aria-describedby="<instance>-desc" data-mw-token="…">
        <desc id="<instance>-desc">…description, then the summary's sentences…</desc>
        …
      </svg>
    </div>
    <table class="mw-frame-table mw-frame-hidden" id="<instance>-table-1">…</table>
  </div>
  ```

  - **The client attributes** (`Macaw.Component.Client.attributes/2`) are on the root in
    the modes that allow hooks, so every hook inside reads its announcements, local keys,
    instance, events and requests from the nearest element carrying them.
  - **The accessible root** (spec/11 §3) is the drawing's `<svg>`: `role="img"`, the
    Frame's name as its `aria-label` (the `title:` option, else the `title` setting, else
    `Macaw.Frame.Summary`'s name) and `aria-describedby` naming its `<desc>`, which holds
    the description (the `description:` option, else the `description` setting, else the
    design's `meta.description`) followed by the summary's sentences, a full stop between
    them when the description has none. The `summary:` option is `true` by default, a
    string replaces the generated sentences, `false` leaves the description alone. It
    carries **no `<title>`**, which a browser shows as a tooltip. The description's id is
    `Context.id(context, "desc")`, unique to the instance and stable across renders.
  - **The data table** (spec/11 §4, `Macaw.Frame.Summary.table/2`) is beside the root,
    never inside it, visually hidden by the stylesheet's `mw-frame-hidden` class.
  - **The keyboard is one tab stop, and needs a socket** (spec/11 §1, §5.6): in `:live`
    only, the drawing element takes `tabindex="0"`, `role="group"` and its `aria-label`,
    and the keyboard's attributes (`Macaw.Frame.Keyboard.attrs/2`); a hook this Frame's
    module declares in `hooks:` (spec/10 §7) is written as its `phx-hook`, and one it
    does not declare is never named. In `:socketless` the drawing element is there with
    none of them, and the summary and the table are the accessible path.
  - **Ids come from `Macaw.Component.Context.id/2`**, so two Frames on a page share none
    and one Frame's are stable across renders.
  - **Nothing inline:** no `style` attribute, no `<style>` element, no script. Every class
    written has its rule in the static stylesheet, `priv/static/macaw_frame/frame.css`
    (`stylesheet/0`), declared in the Frame's `assets:`; the motion classes are the
    generated sheet's, declared in `stylesheets` (spec/10 §3.6, §5).

  **The four modes** (§4.2): `:live` and `:socketless` write the client attributes and
  the token (`data-mw-token`, on the root and on the image the visual check set reads it
  from); `:neutral` and `:print` write none of them, no hook element, no event wire and no
  token, so the SVG alone is drawn, in the context's theme and size, with its accessible
  root and its table. **The layers** (spec/10 §2.6, §2.7): each layer's target is
  `Macaw.Frame.Render.Target`'s, chosen at compile; a frame whose layers are all SVG,
  every frame outside live mode among them, is one `<svg>` and has no layer container. A
  live frame with a layer on a canvas is the container `<div class="mw-frame-layers">`,
  named and described as the root is (its description a visually hidden paragraph), its
  canvases first, each the hook's element holding its `<canvas>`: a commands canvas its
  stream (`<i data-c="…" data-k="…">` in a hidden `<div data-mw-stream>`), a binary or
  incremental canvas the prefix of its segments (`data-mw-segments`), whose raw bytes
  `segments/1` hands the runtime (spec/10 §6, macaw_live spec/05 §9); then the SVG layer,
  then the text layer, a binary canvas's texts as SVG (the stream carries none, §4.6),
  every layer `aria-hidden`. A drawing made with canvases rendered outside live mode is
  one `<svg>` again, its canvases' layers written as SVG beneath the rest (`svg/1`). A
  `:socketless` render, the first render of a live page, carries the drawing `segments/1`
  answers in its hidden stream element (macaw_component spec/02 §7.6), so the runtime
  has every segment before a socket joins.

  **Drawn states** (§4.3) are `Macaw.Frame.Drawn`'s: the higher of the assigned state and
  the value's own; its notice a banner before a held drawing, in the drawing's place with
  none.

  A render computes nothing a transition could have: no data step, no realization, no
  compilation and no summary, which the realization made; it writes the drawing's SVG as
  the value holds it, and reads only the held tables' shown rows for the data table. Two
  renders of equal assigns are byte for byte equal.
  """

  alias Macaw.Component.{Client, Context, Mode}
  alias Macaw.Draw.Render.Segments
  alias Macaw.Frame.{Drawn, Keyboard, Summary, Value}

  @svg_ns "http://www.w3.org/2000/svg"
  # A series legend's entry as the furniture writes it (attributes sorted by name).
  @legend_entry ~r/class="mw-legend-item"[^>]*data-series="/

  # The hook that replays each canvas target (spec/10 §7.9).
  @canvas_hooks %{canvas: "FrameCanvas", binary: "FrameBinary", incremental: "FrameIncremental"}
  @stylesheet "priv/static/macaw_frame/frame.css"

  @doc "The Frame's static stylesheet in this package, relative to its root (spec/10 §3.6)."
  @spec stylesheet() :: String.t()
  def stylesheet, do: @stylesheet

  @doc """
  The Frame's markup for `assigns` (`Macaw.Component.Assigns`: `context`, `settings`,
  `declarations`, `drawn` and `value`), as the Frame `module` renders it (§4): the hooks
  it writes are those `module` declares. Options (spec/11 §3): `title:`, `description:`
  and `summary:` (`true`, a string, or `false`).
  """
  @spec render(map(), module(), keyword()) :: Phoenix.HTML.safe()
  def render(assigns, module \\ Macaw.Frame, opts \\ [])

  def render(%{context: %Context{} = context} = assigns, module, opts) when is_list(opts) do
    value = if is_struct(Map.get(assigns, :value), Value), do: assigns.value, else: %Value{}
    hooked? = Mode.allows?(context.mode, :hooks)
    keyboard? = context.mode == :live
    tokened? = Mode.allows?(context.mode, :tokens) and value.token != nil
    state = Drawn.state(Map.get(assigns, :drawn, :live), value)
    summary = Summary.new(value)
    title = title(assigns, value, opts)
    desc_id = Context.id(context, "desc")
    token = if tokened?, do: [{"data-mw-token", value.token}], else: []

    root =
      [{"class", "mw-frame"}, {"id", Context.id(context, "frame")}] ++
        token ++
        client(assigns, context, hooked?) ++
        if(hooked?, do: group(value) ++ resize(context, module), else: [])

    live? = context.mode == :live

    notice = Drawn.notice(state, context)

    body =
      case value.drawing do
        %{svg: svg, size: {w, h}, canvases: [_ | _] = canvases} when context.mode == :live ->
          drawing =
            [{"class", "mw-frame-drawing"}, {"id", Context.id(context, "drawing")}] ++
              if(keyboard?,
                do: Keyboard.attrs(value, title) ++ hook(module, "FrameKeyboard"),
                else: []
              )

          container =
            [{"class", "mw-frame-layers"}] ++
              Enum.map(Summary.attrs(%{summary | name: title}, desc_id), fn {k, v} ->
                {Atom.to_string(k), v}
              end) ++
              token ++
              tooltip(value, context, module, hooked?) ++
              if(live?, do: hit_index(value), else: [])

          {open, close} = wrappers(value, context, module, hooked?)

          [
            notice,
            "<div",
            attrs(drawing),
            ">",
            open,
            "<div",
            attrs(container),
            "><p class=\"mw-frame-hidden\" id=\"",
            desc_id,
            "\">",
            escape(description(assigns, value, summary, opts)),
            "</p>",
            items(value, live?),
            backdrop(value.drawing, w, h),
            Enum.with_index(canvases, &canvas(&1, &2, value, context, module)),
            "<svg",
            attrs([
              {"xmlns", @svg_ns},
              {"class", "mw-frame-svg mw-frame-layer mw-frame-pass"},
              {"aria-hidden", "true"},
              {"viewBox", "0 0 #{number(w)} #{number(h)}"},
              {"width", number(w)},
              {"height", number(h)}
            ]),
            ">",
            svg,
            "</svg>",
            text_layers(canvases ++ attribution(value.drawing), w, h),
            "</div>",
            close,
            "</div>"
          ]

        %{svg: _, size: {w, h}} = drawing ->
          svg = svg(drawing)

          image =
            [{"xmlns", @svg_ns}, {"class", "mw-frame-svg"}] ++
              Enum.map(Summary.attrs(%{summary | name: title}, desc_id), fn {k, v} ->
                {Atom.to_string(k), v}
              end) ++
              [
                {"viewBox", "0 0 #{number(w)} #{number(h)}"},
                {"width", number(w)},
                {"height", number(h)}
              ]

          drawing =
            [{"class", "mw-frame-drawing"}, {"id", Context.id(context, "drawing")}] ++
              if(keyboard?,
                do: Keyboard.attrs(value, title) ++ hook(module, "FrameKeyboard"),
                else: []
              )

          {open, close} = wrappers(value, context, module, hooked?)

          [
            notice,
            "<div",
            attrs(drawing),
            ">",
            open,
            "<svg",
            attrs(image ++ token ++ tooltip(value, context, module, hooked?)),
            "><desc id=\"",
            desc_id,
            "\">",
            escape(description(assigns, value, summary, opts)),
            "</desc>",
            svg,
            "</svg>",
            close,
            "</div>"
          ]

        _none ->
          [notice, Summary.description(%{summary | name: title}, desc_id)]
      end

    {:safe,
     [
       "<div",
       attrs(root),
       ">",
       body,
       tables(value, context, title),
       carried(value, context),
       "</div>"
     ]}
  end

  # The drawing a socketless render carries (macaw_component spec/02 §7.6, spec/10 §6):
  # the first render of a live page holds the drawing `segments/1` answers whole, so the
  # page is complete before a socket joins: one hidden stream element for the instance,
  # under the drawing's token, an `<i>` per segment in drawing order, its bytes Base64.
  # A live render carries none (the runtime renders the cell's), and neutral and print
  # carry no token, so none either.
  defp carried(value, %Context{mode: :socketless, instance: instance}) do
    {token, segments} = Value.segments(value)

    [
      "<div",
      attrs([{"data-mw-stream", instance}, {"data-mw-token", token}, {"hidden", true}]),
      ">",
      for {key, t, bytes} <- segments do
        [
          "<i",
          attrs([
            {"data-k", key},
            {"data-t", t},
            {"data-c", Segments.to_base64(IO.iodata_to_binary(bytes))}
          ]),
          "></i>"
        ]
      end,
      "</div>"
    ]
  end

  defp carried(_value, _context), do: []

  # A canvas layer (spec/10 §2.6, §6, §7.9): the hook's element, the frame's size, holding
  # its `<canvas>` sized by its own attributes. A commands canvas holds its stream, the
  # drawing's commands as the `data-c` of an `<i>` in a hidden `<div data-mw-stream>`; a
  # binary or incremental canvas holds none and names its segments' prefix in
  # `data-mw-segments`, its bytes handed to the runtime by `segments/1`, which carries them
  # raw on a live stream and as Base64 in its own stream element otherwise (macaw_live
  # spec/05 §9). The first canvas is the container's one in-flow layer; every layer is
  # hidden from assistive technology, the container being the image.
  defp canvas(%{target: target, frame: frame} = canvas, i, value, context, module) do
    {w, h} = value.drawing.size
    hook = Map.fetch!(@canvas_hooks, target)

    attrs =
      [
        {"class", "mw-frame-layer mw-frame-canvas" <> if(i == 0, do: " mw-frame-flow", else: "")},
        {"id", Context.id(context, "canvas-#{i}")},
        {"aria-hidden", "true"},
        {"data-mw-width", number(w)},
        {"data-mw-height", number(h)},
        {"data-mw-plot", frame}
      ] ++
        segments(canvas) ++
        if(value.token, do: [{"data-mw-token", value.token}], else: []) ++ hook(module, hook)

    [
      "<div",
      attrs(attrs),
      "><canvas",
      attrs([{"width", number(w)}, {"height", number(h)}]),
      "></canvas>",
      stream(canvas),
      "</div>"
    ]
  end

  defp segments(%{prefix: prefix}) when is_binary(prefix), do: [{"data-mw-segments", prefix}]
  defp segments(_canvas), do: []

  # A commands canvas's entries as the drawing holds them, each `{key, text}`: the render
  # writes them and computes nothing. A segment's key is its entry's `data-k`, what a keyed
  # comprehension keys it by.
  defp stream(%{markup: markup}) when is_list(markup),
    do: ["<div data-mw-stream hidden>", for({_k, _t, html} <- markup, do: html), "</div>"]

  defp stream(_canvas), do: []

  # The text layer (spec/10 §2.6): the texts of every binary canvas, SVG over the rest,
  # hidden from assistive technology and transparent to the pointer.
  # The backdrop (spec/10 §2.6, §8): the tile layers' images beneath every other layer.
  defp backdrop(%{backdrop: %{svg: svg}}, w, h) do
    [
      "<svg",
      attrs([
        {"xmlns", @svg_ns},
        {"class", "mw-frame-svg mw-frame-layer mw-frame-pass mw-frame-backdrop"},
        {"aria-hidden", "true"},
        {"viewBox", "0 0 #{number(w)} #{number(h)}"},
        {"width", number(w)},
        {"height", number(h)}
      ]),
      ">",
      svg,
      "</svg>"
    ]
  end

  defp backdrop(_drawing, _w, _h), do: []

  # The tiles' attribution, text over the data in the text layer.
  defp attribution(%{backdrop: %{text: text}}) when is_binary(text), do: [%{text: text}]
  defp attribution(_drawing), do: []

  defp text_layers(canvases, w, h) do
    case for(%{text: text} when is_binary(text) <- canvases, do: text) do
      [] ->
        []

      texts ->
        [
          "<svg",
          attrs([
            {"xmlns", @svg_ns},
            {"class", "mw-frame-svg mw-frame-layer mw-frame-pass mw-frame-text"},
            {"aria-hidden", "true"},
            {"viewBox", "0 0 #{number(w)} #{number(h)}"},
            {"width", number(w)},
            {"height", number(h)}
          ]),
          ">",
          texts,
          "</svg>"
        ]
    end
  end

  @doc false
  # A drawing's whole SVG: the canvases' layers written as SVG, beneath the SVG layers as a
  # live page stacks them, then the SVG it holds. What a render outside live mode writes
  # for a drawing made with canvases (spec/10 §10.1), and what a test reads a whole
  # drawing by.
  @spec svg(map()) :: iodata()
  def svg(%{svg: svg, canvases: [_ | _] = canvases} = drawing) do
    backdrop =
      case Map.get(drawing, :backdrop) do
        %{svg: tiles} -> [tiles]
        _none -> []
      end

    drawn =
      backdrop ++
        for %{scene: scene} <- canvases do
          case Macaw.Draw.Render.render(scene, :svg, resolve: :literal) do
            {:ok, written} -> written
            {:error, _faults} -> []
          end
        end

    IO.iodata_to_binary(splice(svg, drawn))
  end

  def svg(%{svg: svg}), do: svg

  # The canvases' layers go first inside the drawing's scene group.
  defp splice("<g class=\"mw-frame-scene\">" <> rest, drawn),
    do: ["<g class=\"mw-frame-scene\">", drawn, rest]

  defp splice(svg, drawn), do: [drawn, svg]

  # -- the hooks' elements (spec/10 §7) -------------------------------------------------------

  # The resize hook on the frame's container (§7.11): the width is its measurement, the
  # height the frame's aspect, `w:h` of the size the Frame was laid out at.
  defp resize(%Context{size: {w, h}}, module) do
    case hook(module, "FrameResize") do
      [] -> []
      hook -> hook ++ [{"data-mw-aspect", "#{number(w)}:#{number(h)}"}]
    end
  end

  defp resize(_context, _module), do: []

  # The cell's sync group, which names the Frame's `:local` keys (§7.1): none, no key.
  defp group(%Value{compiled: %{context: %{sync: sync}}}) when is_binary(sync) and sync != "",
    do: [{"data-mw-group", sync}]

  defp group(_value), do: []

  # The tooltip's attributes on the image (§7.3): its hook, the hover look.
  defp tooltip(value, context, module, true) do
    case hook(module, "FrameTooltip") do
      [] ->
        []

      hook ->
        [{"id", Context.id(context, "image")} | hook] ++
          Macaw.Frame.Hooks.States.attrs(value, :hover) ++ locate(value)
    end
  end

  defp tooltip(_value, _context, _module, false), do: []

  # The geographic frame whose clicks emit `"locate"` (spec/01 §5.3): its name, for the
  # tooltip hook's `"locate"` request.
  defp locate(%Value{compiled: %{design: design}, drawing: %{models: models}}) do
    interaction = Map.get(design, :interaction) || %{}

    case Map.get(interaction, :locate) == true && acting(models, Map.get(interaction, :frame)) do
      %{name: :geographic, frame: frame} -> [{"data-mw-locate", frame}]
      _none -> []
    end
  end

  defp locate(_value), do: []

  # A canvas drawing's size, which its hit index is in (§7.3).
  defp hit_index(%Value{drawing: %{size: {w, h}}}),
    do: [{"data-mw-size", "#{number(w)},#{number(h)}"}]

  # The hit index as the drawing holds it, keyed pieces in a hidden element (§7.3, §6).
  defp items(%Value{drawing: %{items_markup: [_ | _] = markup}}, true),
    do: ["<div data-mw-items hidden>", for({_key, _text, html} <- markup, do: html), "</div>"]

  defp items(_value, _live?), do: []

  # The hooks around the image, outermost first: the crosshair over a cartesian plot with
  # a layer it reads, its arrays only while armed (§7, §7.4); the brush and the zoom where
  # the document's interaction offers them (§7.5, §7.6); motion where the drawing names
  # identities (§7.8); the legend toggle where an all-SVG drawing has legend entries (§7.7).
  # Each is an element of its own, since an element mounts one hook.
  defp wrappers(value, context, module, true) do
    list =
      [
        crosshair(value, context.mode),
        brush(value),
        zoom(value),
        motion(value),
        legend(value)
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(fn {name, _attrs} -> hook(module, name) != [] end)

    open =
      for {name, extra} <- list do
        id = Context.id(context, String.downcase(String.trim_leading(name, "Frame")))

        [
          "<div",
          attrs([{"class", "mw-frame-hook"}, {"id", id} | hook(module, name)] ++ extra),
          ">"
        ]
      end

    {open, List.duplicate("</div>", length(list))}
  end

  defp wrappers(_value, _context, _module, false), do: {[], []}

  defp crosshair(%Value{crosshair: [_ | _] = armed}, :live), do: {"FrameCrosshair", armed}

  defp crosshair(%Value{} = value, _mode) do
    case Macaw.Frame.Keyboard.crosshair(value, arrays: false) do
      nil ->
        nil

      attrs ->
        {"FrameCrosshair", attrs}
    end
  end

  defp brush(%Value{compiled: %{design: design}, drawing: %{models: models}}) do
    with %{brush: brush} = interaction when brush != nil <- Map.get(design, :interaction) || %{},
         %{} = model <- acting(models, Map.get(interaction, :frame)) do
      [bx, by | _] = model.box
      {left, top} = {bx + model.margin.left, by + model.margin.top}

      {"FrameBrush",
       [
         {"data-mw-brush", to_string(brush)},
         {"data-mw-brush-extent",
          Enum.map_join(
            [left, top, left + model.plot.width, top + model.plot.height],
            ",",
            &number/1
          )}
       ] ++ Macaw.Frame.Hit.x_mapping(model)}
    else
      _none -> nil
    end
  end

  defp brush(_value), do: nil

  # A geographic frame that pans zooms and pans on the client and asks the server for the
  # moved view's box at the end (spec/03 §8.4): its projection's parameters, its name for
  # the request, and the clamp that keeps the tiles' zoom in range.
  defp zoom(%Value{compiled: %{design: design} = compiled, drawing: %{models: models}} = value) do
    interaction = Map.get(design, :interaction) || %{}

    case acting(models, Map.get(interaction, :frame)) do
      %{name: :geographic, frame: frame, projection: %{scale: scale}} = model ->
        if Map.get(interaction, :pan) == true do
          {lo, hi} =
            Macaw.Frame.Hooks.View.clamp(%{scale: scale, max_zoom: max_zoom(compiled, frame)})

          {"FrameZoom",
           [{"data-mw-zoom", Enum.map_join([lo, hi], ",", &number/1)}, {"data-mw-frame", frame}] ++
             Enum.to_list(Macaw.Frame.Coordinates.Geographic.attrs(model))}
        end

      _other ->
        cartesian_zoom(value)
    end
  end

  defp zoom(_value), do: nil

  # The tiles layer's `max_zoom` in `frame` (04 §4.16), `19` by default; `nil` without tiles.
  defp max_zoom(%{layers: layers}, frame) do
    Enum.find_value(layers, fn layer ->
      node = Map.get(layer, :node) || %{}

      if Map.get(layer, :frame) == frame and to_string(Map.get(node, :kind)) == "tiles" do
        node
        |> Map.get(:tiles, %{})
        |> Enum.find_value(19, fn {k, v} ->
          if to_string(k) == "max_zoom" and is_integer(v), do: v
        end)
      end
    end)
  end

  defp max_zoom(_compiled, _frame), do: nil

  defp cartesian_zoom(%Value{compiled: %{design: design}, drawing: %{models: models}}) do
    with %{zoom: zoom} = interaction when zoom != nil <- Map.get(design, :interaction) || %{},
         %{} = model <- acting(models, Map.get(interaction, :frame)) do
      {"FrameZoom", [{"data-mw-zoom", "0.1,10"}] ++ Macaw.Frame.Hit.x_mapping(model)}
    else
      _none -> nil
    end
  end

  defp motion(%Value{drawing: %{svg: svg}}) when is_binary(svg) do
    if String.contains?(svg, "data-mw-exit"), do: {"FrameMotion", []}
  end

  defp motion(_value), do: nil

  # The legend toggle (§7.7): only over a drawing wholly in SVG, where a series' marks are
  # elements the hook can hide; a canvas layer's are pixels.
  defp legend(%Value{drawing: %{svg: svg} = drawing}) when is_binary(svg) do
    if Map.get(drawing, :canvases, []) == [] and Regex.match?(@legend_entry, svg),
      do: {"FrameLegend", []}
  end

  defp legend(_value), do: nil

  defp acting(models, nil), do: models |> Enum.sort() |> Enum.map(&elem(&1, 1)) |> List.first()
  defp acting(models, frame), do: Map.get(models, to_string(frame))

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

  # -- the accessible root (spec/11 §3) -------------------------------------------------------

  @doc """
  The drawing's accessible name (spec/11 §3): the `title:` option, else the `title`
  setting, else the summary's name (the design's `meta.name`, else its first frame's
  kind).
  """
  @spec title(map(), Value.t(), keyword()) :: String.t()
  def title(assigns, %Value{} = value, opts \\ []) do
    settings = Map.merge(Map.get(assigns, :settings) || %{}, value.settings)

    Enum.find_value([Keyword.get(opts, :title), Map.get(settings, "title")], &text/1) ||
      Summary.new(value).name
  end

  # The description the root's `<desc>` holds (§3): the given description, else the
  # design's, then the summary's sentences, a full stop between them when it has none.
  defp description(assigns, value, summary, opts) do
    settings = Map.merge(Map.get(assigns, :settings) || %{}, value.settings)

    given =
      Enum.find_value(
        [Keyword.get(opts, :description), Map.get(settings, "description"), meta(value)],
        &text/1
      )

    sentences =
      case Keyword.get(opts, :summary, true) do
        false -> nil
        text when is_binary(text) -> text(text)
        _true -> text(Summary.text(summary))
      end

    case {given, sentences} do
      {nil, nil} ->
        Summary.new(value).name

      {nil, sentences} ->
        sentences

      {given, nil} ->
        given

      {given, sentences} ->
        if(String.ends_with?(given, [".", "!", "?"]), do: given, else: given <> ".") <>
          " " <> sentences
    end
  end

  defp meta(%Value{compiled: %{design: design}}) do
    case Map.get(design, :meta) do
      %{} = meta -> Map.get(meta, :description)
      _none -> nil
    end
  end

  defp meta(_value), do: nil

  defp text(text) when is_binary(text) and text != "", do: text
  defp text(_none), do: nil

  # -- the data table (spec/11 §4) -------------------------------------------------------------

  defp tables(%Value{drawing: %{}} = value, context, title) do
    case Summary.table(value, context: context, caption: title) do
      {:ok, html} -> html
      {:error, _faults} -> []
    end
  end

  defp tables(_value, _context, _title), do: []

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
