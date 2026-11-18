defmodule Macaw.Frame.Clip do
  @moduledoc """
  Clipping a layer to the plot and culling what the clip would hide (spec/03 §3.5).

  Layers are not clipped by default. With `clip: true` every layer of the frame draws only
  inside the model's `clip/1`: `[0, 0, w, h]` in cartesian, geographic and layout,
  `[−w/2, −h/2, w, h]` in the polar model's centered group, each panel's own in a facet.
  The clip is on each layer's group (`layer/2`); a layer group carrying its own transform
  is wrapped in a plain group that carries the clip, since a clip is in its element's own
  user space (visualize D-211). A layer kind that clips itself (the tiles) is left as it is.

  A clipped frame **culls** first (`cull/2`, visualize #839): of a run of path points
  beyond one edge it keeps the first and last; a shape whose box, widened by twice its
  stroke width and one pixel, lies outside is dropped; what cannot be bounded (a
  non-translate transform, an effect, a non-numeric width, a moving element) is kept. The
  culled picture is pixel for pixel the clipped one. Copied from visualize's
  `Visualize.Chart.Frame.Cull` and `Visualize.Chart.Frame.clip_mark/2`.
  """

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Geometry
  alias Macaw.Layers.Text.Measurer

  @slack 1

  @typedoc "A rectangle, `{x, y, width, height}`."
  @type rect :: {number(), number(), number(), number()}

  @doc """
  A layer's group as a frame draws it (§3.5): as it is when the frame does not clip, or
  culled to the model's clip and carrying it, wrapped when it has a transform or a clip of
  its own. `rect` overrides the model's clip (a facet's panel).
  """
  @spec layer(term(), term(), term()) :: Element.t() | {:error, list()}
  def layer(model, element, rect \\ nil)

  def layer(%Model{node: node} = model, %Element{} = element, rect) do
    if Map.get(node, :clip) == true do
      {x, y, w, h} = rect || rect(model)
      shape = Element.rect(x, y, w, h)
      clip = %{shape: shape, keep: :inside}
      element = cull(element, {x, y, w, h}, Macaw.Frame.Text.measure(model, nil))

      case element do
        %Element{clip: ^clip} -> element
        %Element{attrs: %{"data-clips" => "self"}} -> element
        %Element{transform: nil, clip: nil} -> %{element | clip: clip}
        _transformed -> %{Element.group([element]) | clip: clip}
      end
    else
      element
    end
  end

  def layer(model, element, _rect),
    do:
      Macaw.Frame.Coordinates.types([
        {model, {:struct, Model}, :model},
        {element, {:struct, Element}, :element}
      ])

  defp rect(%Model{module: module} = model) do
    case module.clip(model) do
      {:rect, x, y, w, h} -> {x, y, w, h}
      [{:rect, x, y, w, h} | _] -> {x, y, w, h}
      _other -> {0, 0, model.plot.width, model.plot.height}
    end
  end

  @doc """
  An element with what cannot reach `rect` left out (§3.5): runs of path points beyond
  one edge cut to their ends, shapes wholly outside dropped, what cannot be bounded kept.
  A text is bounded by `measure`, the Frame's resolved measurer
  (`Macaw.Frame.Text.measure/2`, the estimate without one), or measuring options
  (`Macaw.Draw.Text.measurer/1`) resolved once here, their faults answered.
  """
  @spec cull(term(), term(), Measurer.t() | keyword()) :: Element.t() | {:error, list()}
  def cull(element, rect, measure \\ Macaw.Draw.Text.estimate())

  def cull(%Element{} = element, {x, y, w, h}, %Measurer{} = measure)
      when is_number(x) and is_number(y) and is_number(w) and is_number(h) do
    case visit(element, {x, y, x + w, y + h}, {0, 0}, %{}, measure) do
      nil -> %{element | children: [], path: nil, type: :group}
      kept -> kept
    end
  end

  def cull(%Element{} = element, {x, y, w, h} = rect, opts)
      when is_number(x) and is_number(y) and is_number(w) and is_number(h) and is_list(opts) do
    with {:ok, measure} <- Macaw.Draw.Text.measurer(opts), do: cull(element, rect, measure)
  end

  def cull(element, rect, measure),
    do:
      Macaw.Frame.Coordinates.types([
        {element, {:struct, Element}, :element},
        {rect, :rect, :rect},
        {measure, :list, :measure}
      ])

  defp visit(%Element{} = element, edges, offset, inherited, measure) do
    style = Map.merge(inherited, element.style || %{})

    with {:ok, offset} <- translated(element.transform, offset),
         false <- moving?(element),
         false <- effect?(style) do
      shape(element, edges, offset, style, measure)
    else
      _cannot_bound -> element
    end
  end

  defp visit(other, _edges, _offset, _inherited, _measure), do: other

  defp shape(%Element{type: :group, children: children} = group, edges, offset, style, measure),
    do: %{
      group
      | children:
          for(child <- children, kept = visit(child, edges, offset, style, measure), do: kept)
    }

  defp shape(%Element{type: :text} = text, edges, offset, style, measure) do
    with box when box != nil <- text_box(text, style, measure),
         m when is_number(m) <- reach(style),
         true <- outside?(box, edges, offset, m) do
      nil
    else
      _inside_or_unbounded -> text
    end
  end

  defp shape(
         %Element{type: :path, path: %Path{commands: commands}} = element,
         edges,
         offset,
         style,
         _measure
       ) do
    case reach(style) do
      nil -> element
      m -> path(element, commands, edges, offset, m, style)
    end
  end

  defp shape(%Element{} = element, edges, offset, style, _measure) do
    with m when is_number(m) <- reach(style),
         box when box != nil <- Geometry.bounds(element),
         true <- outside?(box, edges, offset, m) do
      nil
    else
      _inside_or_unbounded -> element
    end
  end

  # A path of moves and lines alone is cut in one pass; any other is dropped when its box
  # is outside and otherwise kept as it is.
  defp path(element, commands, edges, offset, m, style) do
    commands = if Enum.all?(commands, &line?/1), do: commands, else: Geometry.absolute(commands)

    if Enum.all?(commands, &line?/1) do
      codes = Enum.map(commands, &code(&1, edges, offset, m))

      mask =
        codes
        |> Enum.zip(commands)
        |> Enum.reject(&(elem(&1, 1) == :Z))
        |> Enum.reduce(15, fn {c, _}, mask -> Bitwise.band(mask, c) end)

      cond do
        commands != [] and mask != 0 -> nil
        laid_over_box?(style) -> element
        true -> cut(element, commands, codes)
      end
    else
      box = Geometry.bounds(element)
      if box != nil and outside?(box, edges, offset, m), do: nil, else: element
    end
  end

  defp line?({:M, _, _}), do: true
  defp line?({:L, _, _}), do: true
  defp line?(:Z), do: true
  defp line?(_other), do: false

  defp cut(%Element{path: path} = element, commands, codes) do
    kept = walk(Enum.zip(commands, codes), 0, [], [])

    if length(kept) == length(path.commands),
      do: element,
      else: %{element | path: %{path | commands: kept}}
  end

  defp walk([], _mask, run, acc), do: Enum.reverse(flush(run, acc))

  defp walk([{{:L, _, _} = line, c} | rest], mask, run, acc) do
    cond do
      Bitwise.band(mask, c) != 0 ->
        walk(rest, Bitwise.band(mask, c), [{line, c} | run], acc)

      run == [] ->
        walk(rest, c, [], [line | acc])

      true ->
        [{_last, last_c} | _] = run
        walk([{line, c} | rest], last_c, [], flush(run, acc))
    end
  end

  defp walk([{{:M, _, _} = move, c} | rest], _mask, run, acc),
    do: walk(rest, c, [], [move | flush(run, acc)])

  defp walk([{:Z, _c} | rest], _mask, run, acc), do: walk(rest, 0, [], [:Z | flush(run, acc)])

  defp flush([], acc), do: acc
  defp flush([{last, _c} | _], acc), do: [last | acc]

  defp code(:Z, _edges, _offset, _m), do: 0

  defp code({_cmd, x, y}, {x0, y0, x1, y1}, {dx, dy}, m) do
    m = m + @slack
    {x, y} = {x + dx, y + dy}

    if(x < x0 - m, do: 1, else: 0) + if(x > x1 + m, do: 2, else: 0) +
      if(y < y0 - m, do: 4, else: 0) + if(y > y1 + m, do: 8, else: 0)
  end

  defp outside?({bx, by, bw, bh}, {x0, y0, x1, y1}, {dx, dy}, m) do
    m = m + @slack
    left = bx + dx
    top = by + dy
    left + bw < x0 - m or left > x1 + m or top + bh < y0 - m or top > y1 + m
  end

  # How far past its geometry an element paints: nothing without a stroke, twice its width
  # with one (a miter at SVG's default limit), `nil` for a width that is no number.
  defp reach(style) do
    case {Map.get(style, :stroke), Map.get(style, :stroke_width, 1)} do
      {stroke, _width} when stroke in [nil, :none, "none"] -> 0
      {_stroke, width} when is_number(width) -> 2 * width
      _unknown -> nil
    end
  end

  defp text_box(%Element{attrs: attrs} = text, style, measure) do
    with x when is_number(x) <- Map.get(attrs, :x),
         y when is_number(y) <- Map.get(attrs, :y),
         size when is_number(size) <- Map.get(style, :font_size, 16) do
      # Generous: twice the Frame's measure of it and an em each side, whatever the anchor.
      across = 2 * Macaw.Draw.Text.width(text.content || "", size, measure) + 2 * size
      down = 2 * 1.5 * size
      {x - across, y - down, 2 * across, 2 * down}
    else
      _not_a_number -> nil
    end
  end

  defp translated(nil, offset), do: {:ok, offset}

  # A transform of translations alone moves the offset; any other operation (a rotation,
  # a scale, a skew, a matrix) leaves the element unbounded, so it is kept whole.
  defp translated(%Transform{operations: operations}, offset) when is_list(operations) do
    Enum.reduce_while(operations, {:ok, offset}, fn
      {:translate, tx, ty}, {:ok, {dx, dy}} when is_number(tx) and is_number(ty) ->
        {:cont, {:ok, {dx + tx, dy + ty}}}

      _other, _acc ->
        {:halt, :error}
    end)
  end

  defp translated(_other, _offset), do: :error

  defp moving?(%Element{attrs: attrs}), do: Map.has_key?(attrs, "data-mw-id")

  defp effect?(style),
    do: Map.get(style, :effect) not in [nil, :none] or Map.has_key?(style, :filter)

  defp laid_over_box?(style) do
    Enum.any?([:fill, :stroke], fn key ->
      case Map.get(style, key) do
        "url(" <> _ -> true
        _plain -> false
      end
    end)
  end
end
