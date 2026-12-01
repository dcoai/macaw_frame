defmodule Macaw.Frame.LayoutRunTest do
  # A layout runs once per realization (spec/04 §1.13.3): the Frame keys each layout's result
  # by its options, its plot size and its input's chunks, through its pipeline.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Frame.{Pipeline, Value}

  defp design do
    %{
      slots: %{"links" => %{fields: ["s", "t"]}, "series" => %{fields: ["a", "b"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
        }
      },
      layers: [
        %{
          kind: "circle",
          data: %{slot: "links", steps: [%{op: "force", fields: ["s", "t"]}]},
          channels: %{"x" => "x", "y" => "y"}
        },
        %{
          kind: "circle",
          data: %{slot: "series", steps: [%{op: "force", fields: ["a", "b"]}]},
          channels: %{"x" => "x", "y" => "y"}
        }
      ]
    }
  end

  defp links, do: delivery([%{"s" => "a", "t" => "b"}, %{"s" => "b", "t" => "c"}])

  defp tree, do: delivery([%{"a" => "p", "b" => "q"}, %{"a" => "q", "b" => "r"}])

  # layouts-run-once
  @tag verifies: ["spec/04-layer-kinds.md#layouts-run-once"]
  test "layouts-run-once", do: layouts_run_once()

  defp layouts_run_once do
    context = context(fixture("line"), bindings: %{}, schemas: %{})
    value = Macaw.Frame.init(%{"design" => design()}, context)
    assert value.faults == []

    value = value |> Value.delivery("links", links()) |> Value.delivery("series", tree())
    assert value.faults == []

    # A delivery to one slot reruns only the layout reading it.
    again = Value.delivery(value, "series", delivery([%{"a" => "p", "b" => "r"}]))
    assert Pipeline.last(again.cache) == %{ran: 1, reused: 1}

    # A size reruns the sized layouts, both of which read the plot.
    sized = Value.size(value, {500, 300})
    assert Pipeline.last(sized.cache) == %{ran: 2, reused: 0}

    # An unchanged input reuses the result by key.
    assert Value.delivery(value, "links", links()) == value
    redrawn = Value.bound(value, "selection", %{"s" => "a"})
    assert Pipeline.last(redrawn.cache) == %{ran: 0, reused: 2}
  end
end
