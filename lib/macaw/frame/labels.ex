defmodule Macaw.Frame.Labels do
  @moduledoc """
  The frame's labels (spec/03 §3.4): one text at its anchor, placed by the model.

  | Anchor | Position | `text-anchor` | Default style |
  |---|---|---|---|
  | `:title` | `(w / 2, −m.top / 2)`, `dy 0.32em` | `middle` | `title` |
  | `:subtitle` | `(w / 2, −4)` | `middle` | `label` |
  | `:caption` | `(0, h + m.bottom − 4)` | `start` | `label` |
  | `{:axis, s}` | the title of the first axis naming `s`, by its side | `middle` | `label` |
  | `{:frame, corner}` | 4 in from the corner (`dy 0.71em` at the top) | `start`, `end` | `label` |
  | `{:frame, :center}` | the plot's middle, the polar origin in a polar frame | `middle` | `label` |
  | `{:data, point}` | the model's `place/2` of the point; nothing when it cannot place it | `start` | `label` |

  A label's style may set `vertical_align`, `margin_x`, `margin_y` and `text_angle`,
  applied along the anchor's **outward direction** (`position/4`); `rotate` turns the text
  about its point, `:tangent` and `:radial` about the model's center with the upright flip
  (`rotation/4`). Copied from visualize's `Visualize.Chart.Frame.Labels`,
  `Visualize.Chart.Frame.Position` and `Visualize.Chart.Label.Polar`.

  A text's rotation is its node's `Macaw.Draw.IR.Transform` (spec/10 §1.3): the anchor's
  turn, then the label's own `rotate` about its point, then the style's `text_angle`.
  """

  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Frame.Furniture
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Layers.Names

  @inset 4
  @baselines %{baseline: nil, middle: "0.32em", top: "0.71em", bottom: "-0.25em"}

  @typedoc "Where a label's text goes: its point, `dy`, text anchor and rotation."
  @type placement :: %{
          required(:x) => number(),
          required(:y) => number(),
          required(:anchor) => :start | :middle | :end,
          optional(:dy) => String.t(),
          optional(:rotate) => number()
        }

  @doc """
  One text per label of `opts[:labels]` (the frame's label nodes) that has a place (§3.4),
  in its style resolved through `opts[:styles]` and the theme.
  """
  @spec generate(term(), term()) :: [Element.t()]
  def generate(%Model{} = model, opts) when is_list(opts) do
    opts
    |> Keyword.get(:labels, [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.flat_map(&label(model, &1, opts))
  end

  def generate(_model, _opts), do: []

  @doc """
  The labels a design draws (spec/02 §6.1): every label node but one whose `show` is
  `false`, in order; anything that is no list of labels draws none.

      iex> Macaw.Frame.Labels.shown([%{text: "a", show: false}, %{text: "b"}])
      [%{text: "b"}]
  """
  @spec shown(term()) :: [map()]
  def shown(labels) when is_list(labels),
    do: Enum.filter(labels, &(is_map(&1) and Map.get(&1, :show) != false))

  def shown(_labels), do: []

  @doc "An axis's title (§3.2): the text placed as a label anchored at the axis's side is."
  @spec axis_title(Model.t(), atom(), String.t(), keyword()) :: [Element.t()]
  def axis_title(model, side, text, opts),
    do: label(model, %{anchor: {:side, side}, text: text}, opts)

  defp label(model, node, opts) do
    anchor = Map.get(node, :anchor)
    default = if anchor == :title, do: "title", else: "label"
    style_stack = Map.get(node, :style, default)
    style = Furniture.style(style_stack, opts)
    style_node = style_node(style_stack, opts)

    case place(model, anchor) do
      nil ->
        []

      %{x: x, y: y} = placement ->
        x = x + number(Map.get(node, :dx))
        y = y + number(Map.get(node, :dy))

        {degrees, text_anchor} =
          rotation(Map.get(node, :rotate), {x, y}, center(model), placement.anchor)

        attrs = put(%{x: x, y: y, class: "mw-label"}, :dy, Map.get(placement, :dy))

        text =
          Element.new(:text,
            attrs: attrs,
            transform: rotated(Map.get(placement, :rotate), degrees, x, y),
            style: Map.put(style, :text_anchor, text_anchor),
            content: text(Map.get(node, :text))
          )

        [
          text
          |> position(style_node, outward(model, anchor), {model.plot.width, model.plot.height})
          |> lined(Map.get(style, :line_height))
        ]
    end
  end

  # A text with a newline is one text of several lines (spec/02 §6.2, D-210, D-234): each
  # line a `tspan` at the text's `x`, the first where the text's own `dy` put it and each
  # next `line_height` em below the last.
  defp lined(%Element{content: content, attrs: attrs} = text, line_height)
       when is_binary(content) do
    case String.split(content, "\n") do
      [_one] ->
        text

      [first | rest] ->
        em = if is_number(line_height) and line_height > 0, do: line_height, else: 1.2
        x = Map.get(attrs, :x, 0)
        {dy, attrs} = Map.pop(attrs, :dy, 0)

        lines = [
          Element.tspan(first, %{x: x, dy: dy})
          | Enum.map(rest, &Element.tspan(&1, %{x: x, dy: "#{em}em"}))
        ]

        %{text | attrs: attrs, content: nil, children: lines}
    end
  end

  defp lined(text, _line_height), do: text

  defp style_node(stack, opts) do
    theme = Macaw.Frame.Coordinates.Common.theme(opts)
    Macaw.Frame.Style.stack(Keyword.get(opts, :styles, %{}), stack, theme)
  end

  defp number(n) when is_number(n), do: n
  defp number(_n), do: 0

  defp put(map, _key, nil), do: map
  defp put(map, key, value), do: Map.put(map, key, value)

  defp text(text) when is_binary(text), do: text
  defp text(parts) when is_list(parts), do: Enum.map_join(parts, "", &part/1)
  defp text(_other), do: ""

  defp part(text) when is_binary(text), do: text
  defp part(_hole), do: ""

  # A rotation the anchor gives (a side title) composed with the label's own.
  defp rotated(nil, nil, _x, _y), do: nil
  defp rotated(turn, nil, _x, _y), do: Transform.rotate(turn)
  defp rotated(nil, degrees, x, y), do: Transform.rotate(Transform.new(), degrees, x, y)
  defp rotated(turn, degrees, x, y), do: Transform.rotate(Transform.rotate(turn), degrees, x, y)

  @doc """
  The center a frame's labels turn about and its `center` anchor sits at: the plot's
  middle, which is the polar origin in a polar frame.
  """
  @spec center(Model.t()) :: {number(), number()}
  def center(%Model{plot: plot}), do: {plot.width / 2, plot.height / 2}

  # -- placement (§3.4) --------------------------------------------------------------------

  @doc "Where an anchor puts a label in the model (§3.4), `nil` for a point it cannot place."
  @spec place(term(), term()) :: placement() | nil
  def place(%Model{plot: p, margin: m}, :title),
    do: %{x: p.width / 2, y: -m.top / 2, dy: "0.32em", anchor: :middle}

  def place(%Model{plot: p}, :subtitle), do: %{x: p.width / 2, y: -@inset, anchor: :middle}

  def place(%Model{plot: p, margin: m}, :caption),
    do: %{x: 0, y: p.height + m.bottom - @inset, anchor: :start}

  def place(%Model{} = model, {:axis, scale}), do: side_title(model, axis_side(model, scale))
  def place(%Model{} = model, {:side, side}), do: side_title(model, side)

  def place(%Model{}, {:frame, :top_left}),
    do: %{x: @inset, y: @inset, dy: "0.71em", anchor: :start}

  def place(%Model{plot: p}, {:frame, :top_right}),
    do: %{x: p.width - @inset, y: @inset, dy: "0.71em", anchor: :end}

  def place(%Model{plot: p}, {:frame, :bottom_left}),
    do: %{x: @inset, y: p.height - @inset, anchor: :start}

  def place(%Model{plot: p}, {:frame, :bottom_right}),
    do: %{x: p.width - @inset, y: p.height - @inset, anchor: :end}

  def place(%Model{} = model, {:frame, :center}) do
    {x, y} = center(model)
    %{x: x, y: y, anchor: :middle}
  end

  def place(%Model{module: module} = model, {:data, point}) when is_list(point) do
    case module.place(model, List.to_tuple(point)) do
      {x, y} when is_number(x) and is_number(y) -> %{x: x, y: y, anchor: :start}
      _unplaced -> nil
    end
  end

  def place(_model, _anchor), do: nil

  defp axis_side(model, scale) do
    axes = Furniture.axis_nodes(model)

    case Enum.find(axes, &Names.same?(Map.get(&1, :scale), scale)) do
      %{side: side} -> side
      nil -> if Names.same?(scale, "y"), do: :left, else: :bottom
    end
  end

  defp side_title(%Model{plot: p, margin: m}, :bottom),
    do: %{x: p.width / 2, y: p.height + m.bottom - 5, anchor: :middle}

  defp side_title(%Model{plot: p, margin: m}, :top),
    do: %{x: p.width / 2, y: -m.top + 5, dy: "0.71em", anchor: :middle}

  defp side_title(%Model{plot: p, margin: m}, :left),
    do: %{x: -p.height / 2, y: -m.left + 15, anchor: :middle, rotate: -90}

  defp side_title(%Model{plot: p, margin: m}, :right),
    do: %{x: p.height / 2, y: -(p.width + m.right - 15), anchor: :middle, rotate: 90}

  defp side_title(model, _other), do: side_title(model, :bottom)

  @doc """
  The outward direction of an anchor (§3.4): away from the plot for titles and captions,
  into the plot for corners, none for the center and data points.
  """
  @spec outward(term(), term()) :: {-1 | 0 | 1, -1 | 0 | 1} | nil
  def outward(_model, anchor) when anchor in [:title, :subtitle], do: {0, -1}
  def outward(_model, :caption), do: {0, 1}
  def outward(_model, {:frame, :top_left}), do: {1, 1}
  def outward(_model, {:frame, :top_right}), do: {-1, 1}
  def outward(_model, {:frame, :bottom_left}), do: {1, -1}
  def outward(_model, {:frame, :bottom_right}), do: {-1, -1}

  def outward(%Model{} = model, {:axis, scale}),
    do: outward(model, {:side, axis_side(model, scale)})

  def outward(_model, {:side, :bottom}), do: {0, 1}
  def outward(_model, {:side, _side}), do: {0, -1}
  def outward(_model, _anchor), do: nil

  # -- how a text sits on its point --------------------------------------------------------

  @doc """
  A placed text with its style node's position keys applied (§3.4; spec/02 §6.3): the
  `text` part's `baseline` (or `vertical_align`) sets its `dy`; its `offset` `[x, y]` (or
  `margin_x` and `margin_y`) moves it along `outward`; its `angle` (or `text_angle`) turns
  it about its own point. `box` is `{width, height}` an offset in `pct` is of.
  """
  @spec position(Element.t(), map(), term(), {number(), number()}) :: Element.t()
  def position(%Element{type: :text} = text, node, outward, {width, height}) when is_map(node) do
    layout = Map.get(node, :text, %{}) |> then(&if(is_map(&1), do: &1, else: %{}))
    get = fn key, part -> Map.get(node, key, Map.get(layout, key, Map.get(layout, part))) end

    {ox, oy} =
      case Map.get(layout, :offset) do
        [ox, oy] -> {ox, oy}
        _none -> {nil, nil}
      end

    mx = sized(Map.get(node, :margin_x, Map.get(layout, :margin_x, ox)), width)
    my = sized(Map.get(node, :margin_y, Map.get(layout, :margin_y, oy)), height)

    text
    |> aligned(get.(:vertical_align, :baseline))
    |> margined(mx, my, outward)
    |> angled(get.(:text_angle, :angle))
  end

  def position(element, _node, _outward, _box), do: element

  defp sized(n, _box) when is_number(n), do: n

  defp sized(size, box) do
    case Macaw.Draw.Units.resolve(size, %{box: box}) do
      {:ok, n} when is_number(n) -> n
      _other -> 0
    end
  end

  defp aligned(text, align) when is_map_key(@baselines, align) do
    case Map.fetch!(@baselines, align) do
      nil -> %{text | attrs: Map.delete(text.attrs, :dy)}
      dy -> %{text | attrs: Map.put(text.attrs, :dy, dy)}
    end
  end

  defp aligned(text, _other), do: text

  defp margined(text, mx, my, {sx, sy}) when mx != 0 or my != 0 do
    attrs = text.attrs |> Map.update(:x, 0, &(&1 + sx * mx)) |> Map.update(:y, 0, &(&1 + sy * my))
    %{text | attrs: attrs}
  end

  defp margined(text, _mx, _my, _outward), do: text

  defp angled(text, angle) when is_number(angle) and angle != 0 do
    x = Map.get(text.attrs, :x, 0)
    y = Map.get(text.attrs, :y, 0)
    %{text | transform: Transform.rotate(text.transform || Transform.new(), angle, x, y)}
  end

  defp angled(text, _angle), do: text

  @doc """
  The rotation of a text at `point` about `center` and the text anchor it leaves
  (visualize `Visualize.Chart.Label.Polar`): `nil` none; a number as it is; `:radial` the
  ray's angle anchored `:start`, flipped a half turn on the left and anchored `:end`;
  `:tangent` a quarter turn from the ray, flipped on the lower half, anchored `:middle`.

      iex> Macaw.Frame.Labels.rotation(:radial, {-10, 0}, {0, 0}, :start)
      {0.0, :end}
      iex> Macaw.Frame.Labels.rotation(:tangent, {0, 10}, {0, 0}, :start)
      {0.0, :middle}
  """
  @spec rotation(term(), {number(), number()}, {number(), number()}, atom()) ::
          {number() | nil, atom()}
  def rotation(nil, _point, _center, anchor), do: {nil, anchor}
  def rotation(degrees, _point, _center, anchor) when is_number(degrees), do: {degrees, anchor}

  def rotation(kind, {px, py}, {cx, cy}, anchor) when kind in [:radial, :tangent] do
    case unit({px - cx, py - cy}) do
      nil ->
        {nil, anchor}

      {ux, uy} ->
        theta = :math.atan2(uy, ux) * 180 / :math.pi()

        case kind do
          :radial when ux < 0 -> {normal(theta + 180), :end}
          :radial -> {normal(theta), :start}
          :tangent when uy > 0 -> {normal(theta - 90), :middle}
          :tangent -> {normal(theta + 90), :middle}
        end
    end
  end

  def rotation(_other, _point, _center, anchor), do: {nil, anchor}

  defp normal(deg) do
    d = :math.fmod(deg * 1.0, 360.0)
    d = if d > 180.0, do: d - 360.0, else: d
    if d <= -180.0, do: d + 360.0, else: d
  end

  defp unit({dx, dy}) do
    len = :math.sqrt(dx * dx + dy * dy)
    if len < 1.0e-9, do: nil, else: {dx / len, dy / len}
  end
end
