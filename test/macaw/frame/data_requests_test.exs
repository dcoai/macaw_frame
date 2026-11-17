defmodule Macaw.Frame.DataRequestsTest do
  # What a slot asks of its request (spec/05 §3): Macaw.Frame.Requests through the Frame's
  # order/2 and reducer/3, reducer/4, and a test surface's requests and fetches
  # (Macaw.Frame.Test.Page, a restated host).
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Data.{Delivery, Table}
  alias Macaw.Frame.Events
  alias Macaw.Frame.Test.Page

  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 10, right: 20, bottom: 10, left: 40}

  doctest Macaw.Frame.Requests

  defp cartesian(x),
    do: %{kind: "cartesian", margin: @margin, scales: %{"x" => x, "y" => %{kind: :linear}}}

  defp top_ten do
    %{
      slots: %{"hosts" => %{fields: ["host", "latency"]}},
      frames: %{"main" => cartesian(%{kind: :band})},
      layers: [
        %{
          kind: "rect",
          data: %{
            slot: "hosts",
            steps: [
              %{op: "sort", field: "latency", order: :descending},
              %{op: "take", n: 10, side: :start}
            ]
          },
          channels: %{"x0" => "host", "x1" => "host", "y0" => 0, "y1" => "latency"}
        }
      ]
    }
  end

  defp series(opts \\ []) do
    x = Keyword.get(opts, :x, %{kind: :time})

    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      interaction: Keyword.get(opts, :interaction, %{}),
      frames: %{"main" => cartesian(x)},
      layers: [
        %{kind: Keyword.get(opts, :kind, "line"), data: "s", channels: %{"x" => "t", "y" => "v"}}
      ]
    }
  end

  # data-order
  @tag verifies: ["spec/05-data-and-state.md#data-order"]
  test "a slot whose layer sorts by latency descending and takes ten answers [{{:role, \"latency\"}, :desc}]; a slot with no leading sort answers []; resolved through the cell's binding the order names the bound field, and a capped delivery holds the first rows in it",
    do: data_order()

  defp data_order do
    settings = %{"design" => top_ten()}
    assert Macaw.Frame.order("hosts", settings) == [{{:role, "latency"}, :desc}]
    assert Component.order(Macaw.Frame, "hosts", settings) == {:ok, [{{:role, "latency"}, :desc}]}
    assert Macaw.Frame.order("s", %{"design" => series()}) == []

    # A take of the last rows asks the reverse, so the head still holds what is shown.
    tail =
      update_in(
        top_ten(),
        [:layers, Access.at(0), :data, :steps, Access.at(1)],
        &Map.delete(&1, :side)
      )

    assert Macaw.Frame.order("hosts", %{"design" => tail}) == [{{:role, "latency"}, :asc}]

    # Through the cell's binding the order names the bound field.
    binding = %{"host" => "name", "latency" => "p99_ms"}

    assert Component.resolve_order(Macaw.Frame, "hosts", settings, binding) ==
             {:ok, [{"p99_ms", :desc}]}

    # A capped delivery holds the first rows in that order: a source of 40 hosts under a
    # ceiling of 10 serves the ten slowest.
    rows = for i <- 1..40, do: %{"name" => "h#{i}", "p99_ms" => rem(i * 17, 41)}

    page =
      Page.new(
        sources: %{
          "lat" =>
            Page.source(%{"name" => %{type: :category}, "p99_ms" => %{type: :number}}, rows)
        },
        cells: %{
          "a" => %{
            module: Macaw.Frame,
            settings: settings,
            slots: %{"hosts" => %{source: "lat", fields: binding}}
          }
        },
        ceiling: 10
      )
      |> Page.start()

    held = page.values["a"].slots["hosts"].table
    slowest = rows |> Enum.map(& &1["p99_ms"]) |> Enum.sort(:desc) |> Enum.take(10)
    assert Macaw.Frame.Columns.read(held, "p99_ms") == slowest
    assert page.values["a"].faults == []
  end

  defp timed(n, step) do
    rows = for i <- 0..(n - 1), do: %{"t" => DateTime.add(@t0, i * step, :second), "v" => i}
    Page.source(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}}, rows)
  end

  # data-window
  @tag verifies: ["spec/05-data-and-state.md#data-window"]
  test "on a test surface, setting window re-fetches exactly the slots whose source has a time window field and leaves a category-only slot unfetched; a time scale following the window spans the served window though the rows cover half of it; the Frame never reads a clock",
    do: data_window()

  defp data_window do
    bars = %{
      slots: %{"c" => %{fields: ["k", "n"]}},
      frames: %{"main" => cartesian(%{kind: :band})},
      layers: [
        %{kind: "rect", data: "c", channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "n"}}
      ]
    }

    categories =
      Page.source(%{"k" => %{type: :category}, "n" => %{type: :number}}, [
        %{"k" => "a", "n" => 1},
        %{"k" => "b", "n" => 2}
      ])

    page =
      Page.new(
        sources: %{"time" => timed(120, 60), "cats" => categories},
        cells: %{
          "line" => %{
            module: Macaw.Frame,
            settings: %{"design" => series(interaction: %{brush: :x})},
            slots: %{"s" => %{source: "time", fields: %{"t" => "t", "v" => "v"}}}
          },
          "bars" => %{
            module: Macaw.Frame,
            settings: %{"design" => bars},
            slots: %{"c" => %{source: "cats", fields: %{"k" => "k", "n" => "n"}}}
          }
        }
      )
      |> Page.start()

    before = length(page.fetches)
    from = DateTime.add(@t0, 600)
    to = DateTime.add(@t0, 1800)

    brushed =
      Page.event(page, "line", Events.brush(page.values["line"].context, "main", from, to))

    assert brushed.state["window"] == %{from: from, to: to}
    assert [%{source: "time"}] = Enum.drop(brushed.fetches, before)
    assert brushed.values["bars"] == page.values["bars"]

    served = brushed.values["line"].slots["s"].delivery.served.window
    assert served == [from, to]

    # A time scale following the window spans the served window, though the rows cover
    # only its first half; an :auto one infers from the rows.
    following = put_in(series(), [:frames, "main", :scales, "x", :domain], :window)
    rows = for i <- 0..10, do: %{"t" => DateTime.add(@t0, i * 60), "v" => i}

    delivery =
      Delivery.new!(rows, served: [window: [@t0, DateTime.add(@t0, 1200)]])

    value = drawn(following, delivery)
    assert value.faults == []

    assert value.drawing.models["main"].scales["x"].domain ==
             x_domain([@t0, DateTime.add(@t0, 1200)])

    auto = drawn(series(), delivery)

    assert auto.drawing.models["main"].scales["x"].domain ==
             x_domain([@t0, DateTime.add(@t0, 600)])

    # The Frame never reads a clock: no module of it names one.
    clock =
      ~r/DateTime\.utc_now|System\.(monotonic_time|system_time|os_time)|:os\.timestamp|:erlang\.(now|monotonic_time|system_time)|NaiveDateTime\.utc_now|Date\.utc_today/

    for file <- Path.wildcard("lib/macaw/frame/**/*.ex") ++ ["lib/macaw/frame.ex"],
        file not in ["lib/macaw/frame/benchmark.ex"] do
      refute File.read!(file) =~ clock, "#{file} reads a clock"
    end
  end

  defp drawn(design, delivery) do
    fixture = %{
      bindings: %{"s" => %{"t" => "t", "v" => "v"}},
      schemas: %{"s" => Macaw.Data.Schema.new!(%{"t" => %{type: :time}, "v" => %{type: :number}})}
    }

    context = Macaw.Frame.Test.Host.context(fixture, size: {560, 200})
    %{"design" => design} |> Macaw.Frame.init(context) |> Macaw.Frame.delivery("s", delivery)
  end

  defp x_domain(window), do: window

  # data-reducer
  @tag verifies: ["spec/05-data-and-state.md#data-reducer"]
  test "a slot read by a line over a 500-pixel plot asks {\"m4\", 500}; one read by bars asks nil; one read by a sum asks :none; with a stand-in for the contract addition, a host's request carries the slot's reducer and two Frames pooled on one source are each reduced their own way",
    do: data_reducer()

  # macaw_component 0.12 has reducer/3 and reducer/4 (Macaw.Frame.Contract), so the
  # "stand-in" is the real callback, called by the host through Component.reducer/4.
  defp data_reducer do
    size = {560, 200}
    assert Macaw.Frame.reducer("s", %{"design" => series()}, size) == {"m4", 500}

    bars =
      put_in(series(), [:layers, Access.at(0)], %{
        kind: "rect",
        data: "s",
        channels: %{"x0" => "t", "x1" => "t", "y0" => 0, "y1" => "v"}
      })

    assert Macaw.Frame.reducer("s", %{"design" => bars}, size) == nil

    summed =
      put_in(series(), [:layers, Access.at(0)], %{
        kind: "line",
        data: %{slot: "s", steps: [%{op: "sum", field: "v", by: "t"}]},
        channels: %{"x" => "t", "y" => "sum"}
      })

    assert Macaw.Frame.reducer("s", %{"design" => summed}, size) == :none
    assert Macaw.Frame.reducer("nothing", %{"design" => series()}, size) == nil

    # The host's request carries the reducer; two Frames pooled on one source share one
    # fetch and are each reduced their own way.
    cell = fn design ->
      %{
        module: Macaw.Frame,
        settings: %{"design" => design},
        slots: %{"s" => %{source: "time", fields: %{"t" => "t", "v" => "v"}}}
      }
    end

    page =
      Page.new(
        sources: %{"time" => timed(4000, 1)},
        cells: %{"line" => cell.(series()), "points" => cell.(series(kind: "symbol"))},
        size: size
      )
      |> Page.start()

    {request, 2000} = Page.request(page, "line", "s")
    assert request.reduce == {"m4", 500}
    {request, 500} = Page.request(page, "points", "s")
    assert request.reduce == nil

    assert [%{readers: 2, budget: 2000}] = Page.fetches(page, "time")
    assert page.values["line"].slots["s"].delivery.served.reduced_with == {"m4", 500}
    assert page.values["points"].slots["s"].delivery.served.reduced_with == {"lttb", 500}
    assert Table.size(page.values["points"].slots["s"].table) == 500
  end
end
