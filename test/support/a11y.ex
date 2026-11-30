defmodule Macaw.Frame.Test.A11y do
  @moduledoc """
  The accessibility tests' Frames (spec/11): a design over row maps or a table, realized
  through `Macaw.Frame`'s transitions as a host drives them, and rendered in a mode.
  """

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Context}
  alias Macaw.Data.{Delivery, Schema, Table}

  @now ~U[2026-01-01 00:00:00Z]

  @doc """
  A realized Frame of `design` over `data` (`%{slot => rows | table}`). Options:
  `schemas:` (`%{slot => Schema}`, else each slot's fields as their packed types),
  `size:` (`{400, 240}`), `instance:` (`"f1"`), `mode:` (`:live`), `units:`, `zone:`,
  `module:` (`Macaw.Frame`).
  """
  def value(design, data, opts \\ []) do
    tables = Map.new(data, fn {slot, rows} -> {slot, table(rows)} end)

    schemas =
      Keyword.get_lazy(opts, :schemas, fn -> Map.new(tables, fn {s, t} -> {s, schema(t)} end) end)

    bindings =
      Map.new(design.slots, fn {slot, %{fields: fields}} -> {slot, Map.new(fields, &{&1, &1})} end)

    module = Keyword.get(opts, :module, Macaw.Frame)
    value = module.init(%{"design" => design}, context(bindings, schemas, opts))

    Enum.reduce(Enum.sort(tables), value, fn {slot, table}, value ->
      module.delivery(value, slot, Delivery.new!(table))
    end)
  end

  @doc "A context for a test Frame."
  def context(bindings, schemas, opts \\ []) do
    {:ok, context} =
      Context.new(
        mode: Keyword.get(opts, :mode, :live),
        instance: Keyword.get(opts, :instance, "f1"),
        size: Keyword.get(opts, :size, {400, 240}),
        now: @now,
        bindings: bindings,
        schemas: schemas,
        # The page's colors for a field's values (#127), `colors:`.
        colors: Keyword.get(opts, :colors, %{}),
        preferences: %{
          zone: Keyword.get(opts, :zone, "Etc/UTC"),
          units: Keyword.get(opts, :units, :as_posted),
          shortcuts: %{}
        }
      )

    context
  end

  @doc "A table of row maps, or the table given."
  def table(%Table{} = table), do: table

  def table(rows) when is_list(rows) do
    {:ok, table} = Table.from(rows)
    table
  end

  @doc "A schema naming every column of a table by its packed type."
  def schema(%Table{} = table) do
    Schema.new!(Map.new(Table.names(table), &{&1, %{type: type(Table.column_type(table, &1))}}))
  end

  defp type(:time), do: :time
  defp type(:number), do: :number
  defp type(:integer), do: :number
  defp type(:float), do: :number
  defp type(_other), do: :category

  @doc "The markup of a realized Frame rendered in `mode` (the value's own by default)."
  def render(value, opts \\ []) do
    context = %{value.context | mode: Keyword.get(opts, :mode, value.context.mode)}
    {:ok, settings} = Component.settings(Macaw.Frame, value.settings)
    {:ok, declarations} = Component.declarations(Macaw.Frame, value.settings)

    {:ok, assigns} =
      Assigns.new(
        context: context,
        settings: settings,
        declarations: declarations,
        drawn: :live,
        deliveries: %{},
        value: value
      )

    assigns
    |> then(&Macaw.Frame.Render.render(&1, Macaw.Frame, Keyword.get(opts, :render, [])))
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  @doc "A cartesian frame node over linear `x` and `y` with a bottom and a left axis."
  def frame(scales \\ %{}) do
    %{
      kind: "cartesian",
      margin: %{top: 10, right: 10, bottom: 30, left: 40},
      scales: Map.merge(%{"x" => %{kind: :linear}, "y" => %{kind: :linear}}, scales),
      axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}]
    }
  end

  @doc "The 51-point line spec/11 §2.5 says the sentences of."
  def line_rows do
    for i <- 0..50 do
      y =
        case i do
          41 -> 101
          50 -> 15.96
          i -> 20 + i * 1.5
        end

      %{"x" => i, "y" => y}
    end
  end

  @doc "A one-layer line design over slot `s` with fields `x` and `y`."
  def line_design(extra \\ %{}) do
    Map.merge(
      %{
        slots: %{"s" => %{fields: ["x", "y"]}},
        frames: %{"main" => frame()},
        layers: [%{kind: "line", data: "s", channels: %{"x" => "x", "y" => "y"}}]
      },
      extra
    )
  end
end
