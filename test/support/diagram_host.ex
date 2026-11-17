defmodule Macaw.Frame.Test.DiagramHost do
  @moduledoc """
  A diagram read from a text form, hosted as a Frame (spec/02 §11.3, spec/13 §7.3): its
  design placed with each slot's static rows delivered to it as a source would deliver
  them, the slot's fields bound by name, so a test reads the Frame's drawing of the text.
  """

  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.Test.Host

  @doc "A host fixture of a design whose slots hold static rows."
  @spec fixture(map(), String.t()) :: map()
  def fixture(design, name \\ "diagram") do
    slots = Map.get(design, :slots, %{})

    schemas =
      Map.new(slots, fn {slot, node} ->
        identity = for {field, facts} <- node.requires, :identity in facts, do: field

        fields =
          Map.new(node.fields, fn field ->
            type = %{type: Map.get(node.types, field, :text)}
            {field, if(field in identity, do: Map.put(type, :identity, true), else: type)}
          end)

        {slot, Schema.new!(fields)}
      end)

    deliveries =
      Map.new(slots, fn {slot, node} ->
        {:ok, delivery} = Delivery.new(node.rows)
        {slot, delivery}
      end)

    bindings = Map.new(slots, fn {slot, node} -> {slot, Map.new(node.fields, &{&1, &1})} end)

    %{
      name: name,
      settings: %{"design" => design},
      deliveries: deliveries,
      bindings: bindings,
      schemas: schemas,
      events: []
    }
  end

  @doc "The Frame's value of a design after every slot's rows are delivered, at `size`."
  @spec value(map(), {pos_integer(), pos_integer()}) :: term()
  def value(design, size \\ {480, 360}),
    do: Host.value(fixture(design), context_opts: [size: size, mode: :socketless])
end
