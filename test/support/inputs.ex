defmodule Macaw.Frame.Test.Inputs do
  @moduledoc """
  Test layers for the coordinate models (spec/03 §1.1): what a model realizes from, the
  layers' rows packed as `Macaw.Data.Table`s, until the layer kinds of step 4 build them.
  """

  alias Macaw.Data.Table

  @doc """
  A layer input: `kind`, its channels, its columns (`[{name, type, values}]`) packed as a
  table, and options merged in (`:slot`, `:scales`, `:offset`, `:colors`, `:index`, …).
  """
  def layer(kind, channels, columns, opts \\ []) do
    table = if columns == nil, do: nil, else: Table.new!(columns)

    %{index: 0, kind: kind, channels: channels, table: table, slot: "s"}
    |> Map.merge(Map.new(opts))
  end

  @doc "Inputs over the layers, indexed in order, and optional slots."
  def inputs(layers, slots \\ %{}, design \\ nil) do
    layers =
      layers
      |> Enum.with_index()
      |> Enum.map(fn {l, i} ->
        Map.put_new(l, :index, i) |> Map.put(:index, Map.get(l, :index_as, i))
      end)

    base = %{layers: layers, slots: slots}
    if design, do: Map.put(base, :design, design), else: base
  end

  @doc "A slot input: its rows as a table and its schema."
  def slot(columns, schema \\ nil),
    do: %{
      table: if(columns, do: Table.new!(columns)),
      schema: schema && Macaw.Data.Schema.new!(schema)
    }
end
