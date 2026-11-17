defmodule Macaw.Frame.Test.LayerDraw do
  @moduledoc """
  Drawing one layer as the Frame would (spec/04 §1): its node checked against its kind,
  its model realized over its rows (the scales inferred from its readings), and its group
  drawn and rendered.
  """

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Coordinates, Layer, Layers}

  @doc "The kind module of a first-cut name."
  def kind(name) do
    {:ok, registry} = Layers.registry([])
    {:ok, kind} = Layers.fetch(registry, name)
    kind
  end

  @doc "A table of row maps (or the table itself)."
  def table(%Table{} = table), do: table

  def table(rows) do
    {:ok, table} = Table.from(rows)
    table
  end

  @doc "The frame's model realized over the layer's rows."
  def model(frame, node, table, opts \\ []) do
    {:ok, models} = Coordinates.registry([])

    channels =
      node
      |> Map.get(:channels, %{})
      |> Map.new(fn {k, v} -> {to_string(k), Layer.reading(v)} end)

    inputs = %{
      layers: [
        %{
          index: 0,
          kind: to_string(node.kind),
          channels: channels,
          scales: Map.get(node, :scales, %{}),
          offset: Map.get(node, :offset, %{}),
          slot: "s",
          table: table,
          label: Map.get(node, :label)
        }
      ],
      slots: %{
        "s" => %{
          table: table,
          schema: Keyword.get(opts, :schema),
          served: Keyword.get(opts, :served, %{})
        }
      },
      design: %{frames: %{"main" => frame}}
    }

    {:ok, model} =
      Coordinates.realize(models, frame, inputs,
        name: "main",
        size: Keyword.get(opts, :size, {200, 120})
      )

    model
  end

  @doc """
  `{group, svg, layer, model}` of a layer node over rows in a frame. Options: `schema:`,
  `served:`, `resolution:`, `size:`, `theme:` and `path:`.
  """
  def draw(node, rows, frame, opts \\ []) do
    kind = kind(to_string(node.kind))
    table = table(rows)
    model = model(frame, node, table, opts)

    {:ok, layer} =
      Layer.checked(
        node,
        [kind: kind] ++
          Keyword.take(opts, [:schema, :served, :resolution, :theme, :path, :styles])
      )

    layer = Map.put(layer, "frame", "main")
    {:ok, group} = kind.draw(layer, table, model)
    {:ok, svg} = Render.to_string(group, :svg, [])
    {group, svg, layer, model}
  end

  @doc "Every element of a scene, depth first."
  def all(%Element{children: children} = element), do: [element | Enum.flat_map(children, &all/1)]

  @doc "The elements carrying a row key."
  def keyed(group), do: group |> all() |> Enum.filter(&Map.has_key?(&1.attrs, "data-row"))

  @doc "The elements of a type."
  def of_type(group, type), do: group |> all() |> Enum.filter(&(&1.type == type))

  @doc "A path element's SVG `d`."
  def d(%Element{path: path}), do: Render.path_data(path, :svg)

  @doc "The label texts of a layer group."
  def labels(group),
    do:
      group
      |> all()
      |> Enum.filter(&(&1.type == :text and Map.get(&1.style, :class) == "mw-layer-label"))
end
