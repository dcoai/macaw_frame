defmodule Macaw.Frame.Summary.Identities do
  @moduledoc """
  The keyboard's points of a data layer that draws no number (spec/11 §5.2, §5.3): a grid
  of states, a status strip, a row of glyphs. Copied from visualize's
  `Visualize.Chart.Summary.Identities`, without its inferred identity: a pick never infers
  one (spec/01 §5.3), so its rows are reached by the slot's **declared** identity, and a
  slot that declares none is read by the layer's tooltip fields alone.

  Its rows are a series of their own, named by the layer's `id`, else its slot, else its
  kind, every row in data order. A point's position is the center of what it draws; its
  readout is its identity as `field value` (a composite's fields in name order), then the
  layer's tooltip template with the row's fields in it, trimmed: `cells, 41 of 81: col 4,
  row 4, hidden`. A layer that places both axes on band scales in a cartesian model is a
  **grid** (§5.3), each point carrying its column and row.
  """

  alias Macaw.Data.Schema
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.Columns
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Summary.{Layers, Points}

  @doc false
  # A layer's rows as one run, `[{name, {layer, ordinals, count}}]`, and what the layer
  # holds for its points: its identity's columns and its tooltip's parts, read once.
  @spec runs(map(), non_neg_integer(), term(), map() | nil) :: {list(), map()}
  def runs(entry, id, pixels, key) do
    identity = identity_fields(entry)
    template = template(entry.layer)
    size = Macaw.Data.Table.size(entry.table)

    columns =
      Map.new(identity, fn {field, role} ->
        {field, entry |> Layers.column(role) |> List.to_tuple()}
      end)

    layer = %{
      kind: :identity,
      entry: entry,
      identity: identity,
      columns: columns,
      template: template,
      at: Points.at(entry, pixels, :identity),
      key: key,
      grid?: grid?(entry)
    }

    ordinals =
      cond do
        identity != [] ->
          for i <- 0..(size - 1)//1,
              Enum.all?(identity, fn {field, _role} ->
                elem(Map.fetch!(columns, field), i) != nil
              end),
              do: i

        template != nil ->
          Enum.to_list(0..(size - 1)//1)

        true ->
          []
      end

    runs =
      case ordinals do
        [] -> []
        ordinals -> [{name(entry), {id, List.to_tuple(ordinals), length(ordinals)}}]
      end

    {runs, layer}
  end

  @doc false
  # A point's readout after its count: its identity, then its tooltip's text.
  @spec said(map(), non_neg_integer()) :: String.t()
  def said(layer, ordinal) do
    identity =
      case identity(layer, ordinal) do
        nil ->
          nil

        fields ->
          fields |> Enum.sort() |> Enum.map_join(", ", fn {f, v} -> "#{f} #{Layers.plain(v)}" end)
      end

    [identity, tooltip(layer, ordinal)]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(", ")
  end

  @doc false
  # A point's declared identity, `%{field => value}`, or `nil` where its slot declares none.
  @spec identity(map(), non_neg_integer()) :: map() | nil
  def identity(%{identity: []}, _ordinal), do: nil

  def identity(%{identity: identity, columns: columns}, ordinal),
    do:
      Map.new(identity, fn {field, _role} ->
        {field, elem(Map.fetch!(columns, field), ordinal)}
      end)

  # The slot's declared identity, each source field with the role the layer reads it by.
  defp identity_fields(%{schema: %Schema{} = schema, bindings: bindings, table: table}) do
    roles = for {role, field} <- bindings || %{}, is_binary(field), into: %{}, do: {field, role}

    for field <- Schema.identity(schema),
        field = to_string(field),
        role = Map.get(roles, field, field),
        Columns.type(table, role) != nil,
        do: {field, role}
  end

  defp identity_fields(_entry), do: []

  # A layer is named by its `id`, else the slot it draws, else its kind.
  defp name(%{node: node} = entry) do
    case Map.get(node, :id) || Map.get(node, "id") do
      id when is_binary(id) and id != "" -> id
      id when is_atom(id) and id not in [nil, true, false] -> Atom.to_string(id)
      _none -> entry.slot || entry.kind
    end
  end

  # Both position axes on band scales in a cartesian model: a grid of cells.
  defp grid?(%{outer: %Model{name: :cartesian}, model: %Model{scales: scales}} = entry) do
    Enum.all?([["x", "x0"], ["y", "y0"]], fn pair ->
      Enum.any?(pair, fn channel ->
        Layers.channel_field(entry, channel) != nil and
          match?(%Band{}, Map.get(scales, Layers.scale_of(entry, channel)))
      end)
    end)
  end

  defp grid?(_entry), do: false

  # The tooltip template split once into its text and the fields it names, `{field}`.
  defp template(layer) do
    case Map.get(layer, "tooltip") do
      %{} = tooltip ->
        case Map.get(tooltip, "template") || Map.get(tooltip, :template) do
          template when is_binary(template) ->
            ~r/\{([^}]+)\}/
            |> Regex.split(template, include_captures: true)
            |> Enum.with_index()
            |> Enum.map(fn
              {text, i} when rem(i, 2) == 0 -> text
              {"{" <> field, _i} -> {:field, String.trim_trailing(field, "}")}
            end)

          _none ->
            nil
        end

      _none ->
        nil
    end
  end

  # The template with the row's fields in it, trimmed, each field read for the row alone.
  defp tooltip(%{template: nil}, _ordinal), do: nil

  defp tooltip(%{template: parts, entry: entry}, ordinal) do
    parts
    |> Enum.map_join(fn
      {:field, field} ->
        case Columns.read(entry.table, field, window: {ordinal, 1}) do
          [value] when value != nil -> Layers.named(Layers.names(entry, field), value)
          _none -> ""
        end

      text ->
        text
    end)
    |> String.trim()
  end
end
