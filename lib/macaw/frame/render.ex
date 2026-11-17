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
  canvases first, each the hook's element holding its `<canvas>` and its stream
  (`<i data-c="…" data-seq="…">` in a hidden `<div data-mw-stream>`), then the SVG layer,
  then the text layer, a binary canvas's texts as SVG (the stream carries none, §4.6),
  every layer `aria-hidden`. A drawing made with canvases rendered outside live mode is
  one `<svg>` again, its canvases' layers written as SVG beneath the rest (`svg/1`).

  **Drawn states** (§4.3) are `Macaw.Frame.Drawn`'s: the higher of the assigned state and
  the value's own; its notice a banner before a held drawing, in the drawing's place with
  none.

  A render computes nothing a transition could have: no data step, no realization, no
  compilation and no summary, which the realization made; it writes the drawing's SVG as
  the value holds it, and reads only the held tables' shown rows for the data table. Two
  renders of equal assigns are byte for byte equal.
  """

  alias Macaw.Component.{Client, Context, Mode}
  alias Macaw.Frame.{Drawn, Keyboard, Summary, Value}

  @svg_ns "http://www.w3.org/2000/svg"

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
        token ++ client(assigns, context, hooked?)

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
              end) ++ token

          [
            notice,
            "<div",
            attrs(drawing),
            "><div",
            attrs(container),
            "><p class=\"mw-frame-hidden\" id=\"",
            desc_id,
            "\">",
            escape(description(assigns, value, summary, opts)),
            "</p>",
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
            text_layers(canvases, w, h),
            "</div></div>"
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

          [
            notice,
            "<div",
            attrs(drawing),
            "><svg",
            attrs(image ++ token),
            "><desc id=\"",
            desc_id,
            "\">",
            escape(description(assigns, value, summary, opts)),
            "</desc>",
            svg,
            "</svg></div>"
          ]

        _none ->
          [notice, Summary.description(%{summary | name: title}, desc_id)]
      end

    {:safe, ["<div", attrs(root), ">", body, tables(value, context, title), "</div>"]}
  end

  # A canvas layer (spec/10 §2.6, §6, §7.9): the hook's element, the frame's size, holding
  # its `<canvas>` sized by its own attributes and its stream, the drawing's commands as
  # the `data-c` of an `<i>` in a hidden `<div data-mw-stream>`. The first canvas is the
  # container's one in-flow layer; every layer is hidden from assistive technology, the
  # container being the image.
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
        if(value.token, do: [{"data-mw-token", value.token}], else: []) ++ hook(module, hook)

    [
      "<div",
      attrs(attrs),
      "><canvas",
      attrs([{"width", number(w)}, {"height", number(h)}]),
      "></canvas><div data-mw-stream hidden>",
      stream(canvas),
      "</div></div>"
    ]
  end

  # The stream's entries as the drawing holds them, each `{key, text}`: the render writes
  # them and computes nothing.
  # A segment's key is its entry's `data-k`, what a keyed comprehension keys it by; an
  # incremental record's is its `data-seq`, which the hook replays in order (§4.9).
  defp stream(%{stream: entries, target: target}) when is_list(entries) do
    name = if target == :incremental, do: "data-seq", else: "data-k"
    for {key, text} <- entries, do: ["<i", attrs([{"data-c", text}, {name, key}]), "></i>"]
  end

  defp stream(_canvas), do: []

  # The text layer (spec/10 §2.6): the texts of every binary canvas, SVG over the rest,
  # hidden from assistive technology and transparent to the pointer.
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
  def svg(%{svg: svg, canvases: [_ | _] = canvases}) do
    drawn =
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
