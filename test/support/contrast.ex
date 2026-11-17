defmodule Macaw.Frame.Test.Contrast do
  @moduledoc """
  Label contrast on a drawn Frame (spec/13 §3, §8; spec/04 §1.8.3): every inline label
  drawn over a filled element of its layer, paired with the element its point lies in, and
  the contrast of its ink on that element's fill, composited over the theme's background
  when the fill is translucent. `failures/2` answers each pair under 4.5:1.

  A layer labeling each of its elements pairs them in order (a label outside its rectangle
  or circle, as a Sankey node's, or one not centered on its path, as a chord group's
  outward label, is beside it and not judged); otherwise an element's area is
  its rectangle or circle, or a path's box of points, and a label inside several takes the
  smallest. A label inside none has nothing under it and is not judged.
  """

  alias Macaw.Layers.{Color, Theme}

  @doc "The labels of `svg` reading under `ratio` on their elements, `{text, ink, fill, ratio}`."
  @spec failures(String.t(), Theme.t(), number()) :: [tuple()]
  def failures(svg, %Theme{} = theme, ratio \\ 4.5) do
    {:ok, background} = Theme.resolve(theme, :background, :literal)

    for group <- groups(svg),
        shapes = shapes(group),
        shapes != [],
        labels = labels(group),
        {{text, x, y, ink, series, _anchor}, i} <- Enum.with_index(labels),
        shape = by_series(shapes, series) || paired(shapes, labels, i, x, y),
        shape != nil,
        fill = composite(shape.fill, shape.opacity, background),
        ink = parse(ink),
        fill != nil and ink != nil,
        contrast = Color.contrast(ink, fill),
        contrast < ratio,
        do: {text, Color.to_hex(ink), Color.to_hex(fill), contrast}
  end

  @doc "How many inline labels `svg` draws."
  @spec labels_drawn(String.t()) :: non_neg_integer()
  def labels_drawn(svg), do: length(Regex.scan(~r/class="mw-layer-label"/, svg))

  defp groups(svg) do
    svg
    |> String.split(~r/<g class="mw-layer /)
    |> Enum.drop(1)
  end

  defp group_attr(group, name) do
    case Regex.run(~r/^[^>]*\b#{name}="([^"]*)"/, group, capture: :all_but_first) do
      [v] -> v
      nil -> nil
    end
  end

  defp shapes(group) do
    # A labeled layer holds its elements in a group of their own, which carries the paint.
    group =
      case Regex.run(~r/<g class="mw-layer-elements"(.*)/s, group, capture: :all_but_first) do
        [elements] -> elements
        nil -> group
      end

    group_fill = group_attr(group, "fill")

    group_opacity =
      number(group_attr(group, "fill-opacity")) || number(group_attr(group, "opacity")) || 1

    for [tag, attrs] <-
          Regex.scan(~r/<(rect|circle|path) ([^>]*)\/?>/, group, capture: :all_but_first),
        not String.contains?(attrs, "mw-layer-label"),
        fill = attr(attrs, "fill") || group_fill,
        fill not in [nil, "none"],
        box = box(tag, attrs),
        box != nil do
      opacity = (number(attr(attrs, "fill-opacity")) || 1) * group_opacity

      %{
        box: box,
        fill: fill,
        opacity: opacity,
        series: attr(attrs, "data-series"),
        exact?: tag != "path"
      }
    end
  end

  defp labels(group) do
    for [attrs, text] <-
          Regex.scan(~r/<text ([^>]*class="mw-layer-label"[^>]*)>(.*?)<\/text>/s, group,
            capture: :all_but_first
          ),
        x = number(attr(attrs, "x")),
        y = number(attr(attrs, "y")),
        ink = attr(attrs, "fill"),
        x != nil and y != nil and ink != nil,
        do: {text, x, y, ink, attr(attrs, "data-series"), attr(attrs, "text-anchor")}
  end

  # A label carrying its element's series is paired with that element.
  defp by_series(_shapes, nil), do: nil
  defp by_series(shapes, series), do: Enum.find(shapes, &(&1.series == series))

  # A layer labeling every element writes its labels in its elements' order, so the i-th
  # label is the i-th element's; otherwise the element whose area holds the label's point.
  defp paired(shapes, labels, i, x, y) when length(shapes) == length(labels) do
    shape = Enum.at(shapes, i)
    {_text, _x, _y, _ink, _series, anchor} = Enum.at(labels, i)

    cond do
      shape.exact? and not inside?(shape, x, y) -> nil
      not shape.exact? and anchor != "middle" -> nil
      true -> shape
    end
  end

  defp paired(shapes, _labels, _i, x, y), do: under(shapes, x, y)

  defp inside?(%{box: {x0, y0, x1, y1}}, x, y), do: x >= x0 and x <= x1 and y >= y0 and y <= y1

  defp under(shapes, x, y) do
    shapes
    |> Enum.filter(&inside?(&1, x, y))
    |> Enum.min_by(fn %{box: {x0, y0, x1, y1}} -> (x1 - x0) * (y1 - y0) end, fn -> nil end)
  end

  defp box("rect", attrs) do
    with x when x != nil <- number(attr(attrs, "x")),
         y when y != nil <- number(attr(attrs, "y")),
         w when w != nil <- number(attr(attrs, "width")),
         h when h != nil <- number(attr(attrs, "height")) do
      {x, y, x + w, y + h}
    end
  end

  defp box("circle", attrs) do
    with cx when cx != nil <- number(attr(attrs, "cx")),
         cy when cy != nil <- number(attr(attrs, "cy")),
         r when r != nil <- number(attr(attrs, "r")) do
      {cx - r, cy - r, cx + r, cy + r}
    end
  end

  defp box("path", attrs) do
    case attr(attrs, "d") do
      nil ->
        nil

      d ->
        points =
          ~r/(-?[\d.]+(?:e-?\d+)?)[ ,](-?[\d.]+(?:e-?\d+)?)/
          |> Regex.scan(d, capture: :all_but_first)
          |> Enum.map(fn [a, b] -> {number(a), number(b)} end)

        case points do
          [] ->
            nil

          _ ->
            {xs, ys} = Enum.unzip(points)
            {Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)}
        end
    end
  end

  defp attr(attrs, name) do
    case Regex.run(~r/(?:^|\s)#{name}="([^"]*)"/, attrs, capture: :all_but_first) do
      [v] -> v
      nil -> nil
    end
  end

  defp number(nil), do: nil

  defp number(text) do
    case Float.parse(text) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp composite(fill, opacity, background) do
    case parse(fill) do
      nil -> nil
      %Color{} = c when opacity >= 1 -> c
      %Color{} = c -> mix(c, background, opacity)
    end
  end

  defp mix(%Color{} = c, %Color{} = b, a),
    do: %Color{
      r: c.r * a + b.r * (1 - a),
      g: c.g * a + b.g * (1 - a),
      b: c.b * a + b.b * (1 - a),
      opacity: 1.0
    }

  # A color as written: a literal, or a theme's custom property's fallback.
  defp parse("var(" <> rest) do
    case String.split(rest, ",", parts: 2) do
      [_name, fallback] -> fallback |> String.trim() |> String.trim_trailing(")") |> parse()
      _ -> nil
    end
  end

  defp parse(text), do: Color.parse(text)
end
