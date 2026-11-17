defmodule Macaw.Draw.Render.Paint do
  @moduledoc false
  # What every canvas encoder reads off a color and a paint (spec/10 §4.1.1, §4.3.12, §4.4),
  # copied from visualize's `Visualize.IR.Paint` canvas helpers: one reading, so the canvas
  # commands, the binary stream and the SVG-element stream agree on every color.

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Layers.Color

  @doc false
  # A color as RGBA bytes: a term from its channels, unparsed (visualize #1004); text read
  # by `Macaw.Layers.Color.parse/1`, the alpha scaled to 0–255 and rounded; one it cannot
  # read, and `:current_color`, opaque black (spec/10 §4.4). `opacity` multiplies the alpha.
  @spec rgba(term(), number()) :: {0..255, 0..255, 0..255, 0..255}
  def rgba(color, opacity \\ 1)

  def rgba(%Color{} = color, opacity) do
    {r, g, b, a} = Color.to_rgba(color)
    {byte(r), byte(g), byte(b), byte(a * opacity * 255)}
  end

  def rgba(text, opacity) when is_binary(text) do
    case Color.parse(text) do
      %Color{} = color -> rgba(color, opacity)
      nil -> {0, 0, 0, byte(255 * opacity)}
    end
  end

  def rgba(_unread, opacity), do: {0, 0, 0, byte(255 * opacity)}

  defp byte(n), do: n |> round() |> max(0) |> min(255)

  @doc false
  # A color as the canvas takes it, `rgba(r,g,b,a)`; one it cannot read is opaque black.
  @spec canvas_color(term()) :: String.t()
  def canvas_color(color) do
    {r, g, b, a} = rgba(color)
    "rgba(#{r},#{g},#{b},#{Path.format_number(a / 255)})"
  end

  @doc false
  # A style color as a canvas `fillStyle` or `strokeStyle` takes it: a term as CSS writes
  # it, text as it is (spec/10 §4.1.1, visualize #1004).
  @spec css(term()) :: String.t()
  def css(%Color{} = color), do: Color.to_css(color)
  def css(color) when is_binary(color), do: color
  def css(color) when is_atom(color), do: Atom.to_string(color)
  def css(color), do: inspect(color)

  @doc false
  # The stops as a canvas takes them, `[[at, "rgba(r,g,b,a)"]]`, each stop's opacity in its
  # alpha.
  @spec canvas_stops(IRPaint.t()) :: [[number() | String.t()]]
  def canvas_stops(%IRPaint{stops: stops}) do
    for {at, color, opacity} <- stops do
      {r, g, b, a} = rgba(color, opacity)
      [at, "rgba(#{r},#{g},#{b},#{Path.format_number(a / 255)})"]
    end
  end

  @doc false
  # A paint's first color: a gradient's first stop's, a hatch's ink; what a text takes.
  @spec first_color(IRPaint.t()) :: term()
  def first_color(%IRPaint{stops: [{_at, color, _opacity} | _]}), do: color
  def first_color(%IRPaint{color: color}), do: color

  @doc false
  # A linear gradient's line in user units over `box`: the exact image of the box-unit
  # gradient, from where it is 0 to where it is 1 (spec/10 §4.1.1, visualize D-175). The box
  # is an affine map, so the gradient stays linear; its gradient vector in user units is
  # `g = (dx / w, dy / h) / (d·d)` and the line runs from the image of its start to
  # `P₀ + g / |g|²`. A gradient of no length is a line of none at its start.
  @spec linear_line(IRPaint.t(), IRPaint.box()) :: {number(), number(), number(), number()}
  def linear_line(%IRPaint{type: :linear, geometry: g}, {x, y, w, h}) do
    {dx, dy} = {g.x2 - g.x1, g.y2 - g.y1}
    dd = dx * dx + dy * dy
    {x0, y0} = {x + g.x1 * w, y + g.y1 * h}

    if dd == 0 do
      {x0, y0, x0, y0}
    else
      {gx, gy} = {dx / w / dd, dy / h / dd}
      gg = gx * gx + gy * gy
      {x0, y0, x0 + gx / gg, y0 + gy / gg}
    end
  end

  @doc false
  # The node's tight box when it has area, which a gradient is built over; `nil` otherwise.
  @spec area_box(Element.t()) :: IRPaint.box() | nil
  def area_box(node) do
    case IRPaint.bounds(node) do
      {_x, _y, w, h} = box when w > 0 and h > 0 -> box
      _none -> nil
    end
  end

  @doc false
  # A blend as its CSS `mix-blend-mode` word, which `globalCompositeOperation` takes too: an
  # atom's underscore is the word's hyphen, `:color_dodge` `"color-dodge"`.
  @spec blend_word(atom() | String.t()) :: String.t()
  def blend_word(blend), do: blend |> to_string() |> String.replace("_", "-")

  @doc false
  # A dash pattern as the numbers `setLineDash` takes: an SVG `stroke-dasharray`, lengths
  # apart by spaces or commas, or a list, `none` the solid line `[]`; `nil` for one that
  # does not read, which is not drawn (visualize #675).
  @spec dash(term()) :: [number()] | nil
  def dash(nil), do: nil
  def dash(:none), do: []

  def dash(list) when is_list(list),
    do: if(Enum.all?(list, &(is_number(&1) and &1 >= 0)), do: list)

  def dash(string) when is_binary(string) do
    case String.split(string, ~r/[\s,]+/, trim: true) do
      ["none"] ->
        []

      parts ->
        numbers = Enum.map(parts, &Float.parse/1)

        if Enum.all?(numbers, &match?({n, ""} when n >= 0, &1)),
          do: Enum.map(numbers, &elem(&1, 0))
    end
  end

  def dash(_other), do: nil

  @doc false
  # A dash's offset as `lineDashOffset` takes it: a number, or a string that reads as one;
  # `nil` for any other value, which is not drawn (visualize #1154, D-325).
  @spec dash_offset(term()) :: number() | nil
  def dash_offset(offset) when is_number(offset), do: offset

  def dash_offset(string) when is_binary(string) do
    case Float.parse(String.trim(string)) do
      {offset, ""} -> offset
      _unread -> nil
    end
  end

  def dash_offset(_other), do: nil
end
