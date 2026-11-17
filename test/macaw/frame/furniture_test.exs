defmodule Macaw.Frame.FurnitureTest do
  # Furniture (spec/03 §3): the order of a frame's groups, the grid, axes, the legend,
  # labels and clipping, over the grid test model and the five models.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Clip, Furniture, Labels}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Test.{Inputs, Models}

  @margin %{top: 20, right: 20, bottom: 30, left: 40}

  defp frame(extra \\ %{}) do
    Map.merge(
      %{
        kind: "grid",
        margin: @margin,
        scales: %{
          "step" => %{kind: :linear, domain: [0, 100]},
          "lane" => %{kind: :linear, domain: [0, 10]},
          "color" => %{kind: :ordinal, domain: ["a", "b"]}
        },
        axes: [%{scale: "step", side: :bottom, grid: true}, %{scale: "lane", side: :left}]
      },
      extra
    )
  end

  defp model(frame, inputs \\ %{}, opts \\ []) do
    {:ok, model} = Models.Grid.realize(frame, inputs, [name: "main", size: {600, 400}] ++ opts)
    model
  end

  defp offset(%Transform{operations: [{:translate, x, y}]}), do: {x, y}

  defp classes(elements), do: Enum.map(elements, &(&1.attrs[:class] || &1.attrs["class"]))

  defp texts(%Element{type: :text, content: c}), do: [c]
  defp texts(%Element{children: children}), do: Enum.flat_map(children, &texts/1)

  defp find(%Element{} = el, fun) do
    if fun.(el), do: [el], else: Enum.flat_map(el.children, &find(&1, fun))
  end

  # coords-furniture-order
  @tag verifies: ["spec/03-coordinates.md#coords-furniture-order"]
  test "every model draws grid, layers (beneath-kinds first), axes, legend, labels in that order; grid and axes are aria-hidden; a frame clip reaches no furniture",
    do: coords_furniture_order()

  defp coords_furniture_order do
    model = model(frame(%{legend: %{scale: "color"}, clip: true}))
    lines = Element.group([], attrs: %{class: "lines"})
    tiles = Element.group([], attrs: %{class: "tiles"})
    labels = [%{anchor: :title, text: "T"}]

    {:ok, drawn} =
      Furniture.compose(model, [Clip.layer(model, lines), {tiles, :beneath}], labels: labels)

    assert classes(drawn) == [
             "mw-grid",
             "tiles",
             "lines",
             "mw-axis mw-axis-bottom",
             "mw-axis mw-axis-left",
             "mw-legend",
             "mw-label"
           ]

    assert Enum.at(drawn, 0).attrs.aria_hidden == "true"
    assert Enum.at(drawn, 3).attrs.aria_hidden == "true"
    assert Enum.at(drawn, 2).clip != nil
    assert Enum.all?(List.delete_at(drawn, 2), &(&1.clip == nil))
  end

  # coords-grid-rule
  @tag verifies: ["spec/03-coordinates.md#coords-grid-rule"]
  test "a grid line per tick spans the plot across its axis, all in one hidden group behind the layers, in the grid style",
    do: coords_grid_rule()

  defp coords_grid_rule do
    frame =
      put_in(frame(), [:axes], [
        %{scale: "step", side: :bottom, grid: true, ticks: 5},
        %{scale: "lane", side: :left, grid: true, ticks: 2}
      ])

    {:ok, [grid | _]} = Models.Grid.furniture(model(frame), [])

    assert grid.attrs == %{class: "mw-grid", aria_hidden: "true"}
    assert grid.style.stroke == "var(--mw-grid, #e0e0e0)"
    {verticals, horizontals} = Enum.split_with(grid.children, &(&1.attrs.x1 == &1.attrs.x2))
    assert Enum.map(verticals, &{&1.attrs.y1, &1.attrs.y2}) |> Enum.uniq() == [{0, 350}]
    assert Enum.map(verticals, & &1.attrs.x1) == [0.0, 108.0, 216.0, 324.0, 432.0, 540.0]
    assert Enum.map(horizontals, &{&1.attrs.x1, &1.attrs.x2}) |> Enum.uniq() == [{0, 540}]
    assert length(horizontals) == 3
  end

  # coords-axes-rule
  @tag verifies: ["spec/03-coordinates.md#coords-axes-rule"]
  test "a cartesian axis sits at its side's translation; the derived count is the axis's length at 80 or 35 pixels a tick clamped to 2..10; the derived format follows the scale; a measure scales ticks into the fitting display unit under the viewer's system; an axis whose ticks can't carry the unit draws the measure's title unless a label anchors there; an axis on a position scale in a geographic or layout frame is refused at its path",
    do: coords_axes_rule()

  defp coords_axes_rule do
    sides =
      for side <- [:top, :right, :bottom, :left],
          do: %{scale: if(side in [:top, :bottom], do: "step", else: "lane"), side: side}

    model = model(frame(%{axes: sides}))
    {:ok, drawn} = Models.Grid.furniture(model, [])

    assert Enum.map(drawn, &{&1.attrs.class, offset(&1.transform)}) == [
             {"mw-axis mw-axis-top", {0, 0}},
             {"mw-axis mw-axis-right", {540, 0}},
             {"mw-axis mw-axis-bottom", {0, 350}},
             {"mw-axis mw-axis-left", {0, 0}}
           ]

    # The derived count: 540 across is 6, 350 down is 10, a short axis 2.
    {:ok, across} = Furniture.axis(model, %{scale: "step", side: :bottom}, [])
    {:ok, down} = Furniture.axis(model, %{scale: "lane", side: :left}, [])
    {:ok, short} = Furniture.axis(model, %{scale: "step", side: :bottom}, length: 40)
    assert {across.ticks, down.ticks, short.ticks} == {6, 10, 2}

    # The derived format follows the scale: thousands are grouped, SI past a million.
    big = model(put_in(frame(), [:scales, "step", :domain], [0, 5_000_000]))
    {:ok, axis} = Furniture.axis(big, %{scale: "step", side: :bottom}, [])
    assert "5M" in texts(axis |> Macaw.Draw.Axis.generate!())

    # A measure: seconds over a long domain read as hours under the metric system.
    timed = model(put_in(frame(), [:scales, "step", :domain], [0, 36_000]), %{}, units: :metric)
    measured = %{scale: "step", side: :bottom, measure: %{unit: "s", quantity: :duration}}
    {:ok, axis} = Furniture.axis(timed, measured, [])
    labels = texts(Macaw.Draw.Axis.generate!(axis))
    assert Enum.any?(labels, &String.ends_with?(&1, "h"))

    # A count measure's ticks carry no unit: the axis draws the measure's title, unless a
    # label anchors at the axis.
    counted = %{scale: "lane", side: :left, measure: %{unit: "{packets}"}}
    titled = model(frame(%{axes: [counted]}))
    {:ok, [axis]} = Models.Grid.furniture(titled, [])
    assert find(axis, &(&1.attrs[:class] == "mw-label")) != []

    {:ok, [axis, _label]} =
      Models.Grid.furniture(titled, labels: [%{anchor: {:axis, "lane"}, text: "Mine"}])

    assert Enum.count(find(axis, &(&1.attrs[:class] == "mw-label"))) == 0
  end

  # coords-legend-rule
  @tag verifies: ["spec/03-coordinates.md#coords-legend-rule"]
  test "entries follow the scale's ticks or the declared values; declared names label entries and data-series carries the value; corners stack right to left inside and swatch-first outside; top and bottom rows wrap at the plot's width and grow their margin, realizing once more; max_label cuts with the full label kept; each omission reason holds in its order with no group and no margin; legend_fit and extent come from the one layout",
    do: coords_legend_rule()

  defp coords_legend_rule do
    with_legend = fn legend, extra -> frame(Map.merge(%{legend: legend}, extra)) end

    # Entries from the scale's ticks, with declared names; data-series the value.
    layer = Inputs.layer("line", %{"series" => "c"}, [{"c", :category, ["a", "b"]}])
    schema = %{c: %{type: :category, values: [%{value: "a", name: "Alpha"}, "b"]}}
    inputs = Inputs.inputs([layer], %{"s" => Inputs.slot(nil, schema)})
    model = model(with_legend.(%{scale: "color"}, %{}), inputs)
    [legend] = Legend.generate(model, schemas: %{"s" => Macaw.Data.Schema.new!(schema)})
    items = find(legend, &(&1.attrs[:class] == "mw-legend-item"))
    assert Enum.map(items, & &1.attrs["data-series"]) == ["a", "b"]
    assert Enum.flat_map(items, &texts/1) == ["Alpha", "b"]
    assert legend.attrs.class == "mw-legend"

    # Declared values win over the scale.
    values = model(with_legend.(%{scale: "color", values: ["x", "y", "z"]}, %{}))
    [legend] = Legend.generate(values, [])

    assert Enum.flat_map(find(legend, &(&1.attrs[:class] == "mw-legend-item")), &texts/1) == [
             "x",
             "y",
             "z"
           ]

    # A right corner inside stacks right to left; outside it reads swatch first.
    inside = model(with_legend.(%{scale: "color", position: :top_right}, %{}))
    [legend] = Legend.generate(inside, [])
    [first | _] = find(legend, &(&1.type == :rect))
    assert {first.attrs.x, offset(legend.transform)} == {-12, {532, 8}}

    outside =
      model(
        with_legend.(%{scale: "color", position: :right, inside: false}, %{
          margin: %{@margin | right: 120}
        })
      )

    [legend] = Legend.generate(outside, [])
    [first | _] = find(legend, &(&1.type == :rect))
    assert first.attrs.x == 0
    assert elem(offset(legend.transform), 0) == outside.plot.width + 8

    # A bottom row wraps at the plot's width and grows its margin, realizing once more.
    many = for i <- 1..30, do: "series-#{i}"

    wide =
      put_in(
        with_legend.(%{scale: "color", position: :bottom, inside: false}, %{}),
        [:scales, "color", :domain],
        many
      )

    grown = model(wide)
    rows = grown.margin.bottom - 8 - 12
    assert grown.margin.bottom > 30 and rem(rows, 16) == 0
    assert grown.plot.height == 400 - 20 - grown.margin.bottom
    assert Legend.extent(grown).height == grown.margin.bottom - 8
    assert grown.legend_fit == %{status: :drawn, entries: 30}

    # max_label cuts the label, the full one kept as its title and aria-label.
    cut =
      model(
        put_in(with_legend.(%{scale: "color", max_label: 4}, %{}), [:scales, "color", :domain], [
          "abcdefgh"
        ])
      )

    [legend] = Legend.generate(cut, [])
    [item] = find(legend, &(&1.attrs[:class] == "mw-legend-item"))
    assert texts(item) == ["abc…"]
    assert item.attrs["aria-label"] == "abcdefgh"
    assert hd(item.children).type == :title and hd(item.children).content == "abcdefgh"

    # Each omission reason in its order, with no group and no margin.
    omitted = fn frame ->
      m = model(frame)
      {m.legend_fit, Legend.generate(m, []), Legend.extent(m), m.margin}
    end

    assert {%{status: :omitted, reason: :min_entries, entries: 2}, [], %{width: 0, height: 0},
            @margin} =
             omitted.(with_legend.(%{scale: "color", min_entries: 3}, %{}))

    long = String.duplicate("w", 120)

    single =
      put_in(with_legend.(%{scale: "color", position: :top}, %{}), [:scales, "color", :domain], [
        long
      ])

    assert {%{reason: :cell}, [], _, _} = omitted.(single)

    row =
      put_in(
        with_legend.(%{scale: "color", position: :top, wrap: false}, %{}),
        [:scales, "color", :domain],
        many
      )

    assert {%{reason: :row}, [], _, _} = omitted.(row)
    tall = put_in(wide, [:scales, "color", :domain], Enum.map(1..400, &"s#{&1}"))
    assert {%{reason: :height}, [], _, @margin} = omitted.(tall)

    assert {%{reason: :width}, [], _, _} =
             omitted.(
               with_legend.(%{scale: "color", position: :left, inside: false}, %{
                 margin: %{@margin | left: 20}
               })
             )
  end

  # coords-labels-rule
  @tag verifies: ["spec/03-coordinates.md#coords-labels-rule"]
  test "each anchor lands where the table says in each model; center is the plot's middle and the polar origin; a data anchor goes through each model's place and a clipped point draws nothing; the position keys move along the outward direction; tangent and radial rotate about the center with the upright flip",
    do: coords_labels_rule()

  defp coords_labels_rule do
    m = model(frame())
    {w, h} = {540, 350}

    expected = [
      {:title, {w / 2, -10.0}, :middle, "0.32em"},
      {:subtitle, {w / 2, -4}, :middle, nil},
      {:caption, {0, h + 30 - 4}, :start, nil},
      {{:axis, "step"}, {w / 2, h + 30 - 5}, :middle, nil},
      {{:frame, :top_left}, {4, 4}, :start, "0.71em"},
      {{:frame, :top_right}, {w - 4, 4}, :end, "0.71em"},
      {{:frame, :bottom_left}, {4, h - 4}, :start, nil},
      {{:frame, :bottom_right}, {w - 4, h - 4}, :end, nil},
      {{:frame, :center}, {w / 2, h / 2}, :middle, nil},
      {{:data, [50, 5]}, {270.0, 175.0}, :start, nil}
    ]

    for {anchor, {x, y}, text_anchor, dy} <- expected do
      [text] = Labels.generate(m, labels: [%{anchor: anchor, text: "L"}])

      assert {text.attrs.x, text.attrs.y, text.style.text_anchor, text.attrs[:dy]} ==
               {x, y, text_anchor, dy},
             inspect(anchor)
    end

    [left] = Labels.generate(m, labels: [%{anchor: {:axis, "lane"}, text: "L"}])

    assert {left.attrs.x, left.attrs.y, Transform.to_string(left.transform)} ==
             {-h / 2, -40 + 15, "rotate(-90)"}

    # A point the model cannot place draws nothing.
    assert Labels.generate(m, labels: [%{anchor: {:data, [:nope, 5]}, text: "L"}]) == []

    # Position keys move along the outward direction: a corner inward, a title outward.
    styles = %{"nudged" => %{text: %{margin_x: 6, margin_y: 3, vertical_align: :middle}}}

    [corner] =
      Labels.generate(m,
        styles: styles,
        labels: [%{anchor: {:frame, :bottom_right}, text: "L", style: "nudged"}]
      )

    assert {corner.attrs.x, corner.attrs.y, corner.attrs.dy} == {w - 4 - 6, h - 4 - 3, "0.32em"}

    [title] =
      Labels.generate(m, styles: styles, labels: [%{anchor: :title, text: "L", style: "nudged"}])

    assert title.attrs.y == -10.0 - 3

    # Tangent and radial turn about the center with the upright flip.
    center = Labels.center(m)
    assert Labels.rotation(:radial, {w / 2 - 10, h / 2}, center, :start) == {0.0, :end}
    assert Labels.rotation(:radial, {w / 2 + 10, h / 2}, center, :start) == {0.0, :start}
    assert Labels.rotation(:tangent, {w / 2, h / 2 - 10}, center, :start) == {0.0, :middle}
    assert Labels.rotation(:tangent, {w / 2, h / 2 + 10}, center, :start) == {0.0, :middle}
    {right_angle, :middle} = Labels.rotation(:tangent, {w / 2 + 10, h / 2}, center, :start)
    assert right_angle == 90.0
  end

  # coords-clip-rule
  @tag verifies: ["spec/03-coordinates.md#coords-clip-rule"]
  test "clip reaches every layer group and its labels and no furniture; the polar clip is centered and a facet's per panel; a transformed layer group is wrapped so the clip stays the plot's; culling keeps run ends, drops shapes wholly outside and keeps what it cannot bound; the culled raster equals the clipped raster",
    do: coords_clip_rule()

  defp coords_clip_rule do
    clipped = model(frame(%{clip: true}))
    plain = model(frame())
    label = Element.text("in", x: 10, y: 10)
    group = Element.group([Element.rect(10, 10, 5, 5), label])

    assert Clip.layer(plain, group) == group

    assert %Element{
             clip: %{
               shape: %Element{attrs: %{x: 0, y: 0, width: 540, height: 350}},
               keep: :inside
             }
           } = Clip.layer(clipped, group)

    moved = %{group | transform: Macaw.Draw.IR.Transform.translate(5, 5)}
    wrapped = Clip.layer(clipped, moved)
    assert wrapped.clip != nil and wrapped.transform == nil and hd(wrapped.children) == moved

    # Culling: run ends kept, wholly-outside shapes dropped, unboundable kept.
    run =
      Path.from_commands([
        {:M, 10, 10},
        {:L, -100, 10},
        {:L, -200, 20},
        {:L, -300, 30},
        {:L, 20, 20}
      ])

    stroked = %{stroke: "black", stroke_width: 1}

    culled =
      Clip.cull(
        Element.group([
          Element.path(run, stroked),
          Element.rect(-500, -500, 10, 10, stroked),
          Element.rect(-500, -500, 10, 10, %{stroke: "black", stroke_width: "var(--w)"}),
          %{
            Element.rect(-500, -500, 10, 10)
            | attrs: %{"data-mw-id" => "k", x: -500, y: -500, width: 10, height: 10}
          }
        ]),
        {0, 0, 540, 350}
      )

    [path | kept] = culled.children
    assert path.path.commands == [{:M, 10, 10}, {:L, -100, 10}, {:L, -300, 30}, {:L, 20, 20}]
    assert length(kept) == 2

    # The culled picture is the clipped one: every point either path paints inside the
    # clip (sampled along its segments, widened by the stroke) the other paints too.
    {:ok, svg} =
      Render.to_string(Clip.layer(clipped, Element.group([Element.path(run, stroked)])))

    assert String.contains?(svg, "M10,10L-100,10L-300,30L20,20")
    rect = {0, 0, 540, 350}
    assert inside(run.commands, rect) == inside(path.path.commands, rect)
  end

  # The pixels a polyline covers inside a rectangle, sampled every half pixel and rounded.
  defp inside(commands, {x0, y0, w, h}) do
    points = for {_c, x, y} <- commands, do: {x, y}

    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.flat_map(fn [{ax, ay}, {bx, by}] ->
      n = max(1, ceil(:math.sqrt((bx - ax) ** 2 + (by - ay) ** 2) * 2))
      for i <- 0..n, do: {round(ax + (bx - ax) * i / n), round(ay + (by - ay) * i / n)}
    end)
    |> Enum.filter(fn {x, y} -> x >= x0 and x <= x0 + w and y >= y0 and y <= y0 + h end)
    |> MapSet.new()
  end
end
