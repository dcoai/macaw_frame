defmodule Macaw.Frame.Test.PageFlow do
  @moduledoc """
  A page's data flow for `diagrams.page_flow`'s tests (spec/13 §7.5): the shape macaw's
  `Macaw.Page.Graph.describe/1` answers, `%{nodes, edges}`, built here without macaw, which
  this library doesn't depend on.

  - `small/0` is a small page's flow, as macaw answered it (`PageFlow.example/0`);
  - `gen/0` generates pages' flows of that shape: one or two feeds, surfaces with states
    some of which they export, perhaps a mirror of an export on a later surface, perhaps
    a derived source over an export and a feed, and cells each reading a source by a slot,
    perhaps with a request param bound to a state; every id, kind, label, surface and rank
    as `describe/1` gives them;
  - `fixture/2` is the fragment's catalog fixture over a flow, through `PageFlow.rows/1`;
    `value/2` realizes it, and `render/2` renders it socketless, as a page with no
    JavaScript shows it.
  """

  use ExUnitProperties

  alias Macaw.Frame.Catalog
  alias Macaw.Frame.Diagrams.PageFlow
  alias Macaw.Data.Delivery
  alias Macaw.Frame.Fixtures
  alias Macaw.Frame.Test.Host

  @size {700, 450}

  @doc "A small page's data flow, as macaw's `describe/1` answers it."
  @spec small() :: %{nodes: [map()], edges: [map()]}
  def small, do: PageFlow.example()

  @doc "Pages' data flows of `describe/1`'s shape."
  @spec gen() :: StreamData.t(map())
  def gen do
    gen all(
          feeds <- integer(1..2),
          surfaces <-
            list_of(
              tuple(
                {integer(1..2), boolean(), boolean(),
                 list_of(boolean(), min_length: 1, max_length: 2)}
              ),
              min_length: 1,
              max_length: 3
            ),
          derived? <- boolean()
        ) do
      build(feeds, surfaces, derived?)
    end
  end

  # Each surface `sI` holds `n` states `aJ`, exports its first when `exports?`, mirrors
  # the last export before it when `mirror?`, and shows a cell per entry of `cells`, which
  # reads a feed (or the derived source) by its slot and, when `true`, binds its request
  # param to the surface's first state.
  defp build(feeds, surfaces, derived?) do
    feed_ids = for f <- 1..feeds, do: {"source", "f#{f}", nil}

    {nodes, edges, exports} =
      surfaces
      |> Enum.with_index(1)
      |> Enum.reduce({feed_ids, [], []}, fn {{n, exports?, mirror?, cells}, i}, acc ->
        surface(acc, "s#{i}", n, exports?, mirror?, cells, feeds)
      end)

    {nodes, edges} =
      case {derived?, exports} do
        {true, [export | _]} ->
          busy = {"derived", "busy", nil}
          inputs = [{export, busy, "input", "input 0"}, {hd(feed_ids), busy, "input", "input 1"}]
          cell = {"cell", "s1.busy", "s1"}

          {nodes ++ [busy, cell], edges ++ inputs ++ [{busy, cell, "slot", "slot rows"}]}

        _none ->
          {nodes, edges}
      end

    shape(nodes, edges)
  end

  defp surface({nodes, edges, exports}, s, n, exports?, mirror?, cells, feeds) do
    states = for j <- 1..n, do: {"state", "#{s}.a#{j}", s}
    first = hd(states)

    {mirrored, mirror_edges} =
      case {mirror?, exports} do
        {true, [export | _]} ->
          state = {"state", "#{s}.m", s}
          {[state], [{export, state, "mirror", "mirror"}]}

        _none ->
          {[], []}
      end

    {exported, export_edges} =
      if exports?,
        do: {[{"export", "#{s}.e", s}], [{first, {"export", "#{s}.e", s}, "export", "export"}]},
        else: {[], []}

    {cell_nodes, cell_edges} =
      cells
      |> Enum.with_index()
      |> Enum.map(fn {request?, k} ->
        cell = {"cell", "#{s}.c#{k}", s}
        feed = {"source", "f#{rem(k, feeds) + 1}", nil}
        slot = {feed, cell, "slot", "slot rows"}
        bound = List.first(mirrored) || first

        request =
          if request?, do: [{bound, cell, "request", "request rows.service"}], else: []

        {cell, [slot | request]}
      end)
      |> Enum.unzip()

    {nodes ++ states ++ mirrored ++ exported ++ cell_nodes,
     edges ++ mirror_edges ++ export_edges ++ List.flatten(cell_edges), exported ++ exports}
  end

  # The shape `describe/1` answers: each node with its id, kind, label, surface and rank,
  # in rank order; each edge with its ends' ids, kind and label.
  defp shape(nodes, edges) do
    id = fn {kind, label, _surface} -> kind <> ":" <> label end
    ranks = ranks(nodes, edges, id)

    described =
      nodes
      |> Enum.map(fn {kind, label, surface} = node ->
        %{
          id: id.(node),
          kind: String.to_existing_atom(kind),
          label: label,
          surface: surface,
          rank: Map.fetch!(ranks, id.(node))
        }
      end)
      |> Enum.sort_by(&{&1.rank, &1.id})

    %{
      nodes: described,
      edges:
        for {from, to, kind, label} <- edges do
          %{source: id.(from), target: id.(to), kind: String.to_existing_atom(kind), label: label}
        end
    }
  end

  # Each node's rank: 0 for one no edge enters, else one more than its greatest input's.
  defp ranks(nodes, edges, id) do
    inputs = Enum.group_by(edges, fn {_from, to, _, _} -> id.(to) end, &id.(elem(&1, 0)))

    Enum.reduce(nodes, %{}, fn node, ranks -> rank(id.(node), inputs, ranks) end)
  end

  defp rank(node, inputs, ranks) do
    if Map.has_key?(ranks, node) do
      ranks
    else
      from = Map.get(inputs, node, [])
      ranks = Enum.reduce(from, ranks, &rank(&1, inputs, &2))
      Map.put(ranks, node, from |> Enum.map(&(ranks[&1] + 1)) |> Enum.max(fn -> 0 end))
    end
  end

  @doc "The fragment placed with `bind`, its parameters' defaults beneath them."
  @spec design(map()) :: map()
  def design(bind \\ %{}) do
    {:ok, store} = Catalog.store([])
    {:ok, design} = Catalog.place(%{"ref" => "diagrams.page_flow", "bind" => bind}, store)
    design
  end

  @doc """
  The catalog fixture over a page's flow: `diagrams.page_flow`'s own, its slots'
  deliveries the flow's rows through `PageFlow.rows/1` and its design `design`.
  """
  @spec fixture(map(), map()) :: map()
  def fixture(described, design \\ design()) do
    {:ok, rows} = PageFlow.rows(described)

    deliveries =
      Map.new(rows, fn {slot, slot_rows} ->
        {:ok, delivery} = Delivery.new(slot_rows)
        {slot, delivery}
      end)

    %{
      Fixtures.catalog_fixture(PageFlow)
      | deliveries: deliveries,
        settings: %{"design" => design}
    }
  end

  @doc "The fragment realized over a page's flow, socketless at 700 × 450."
  @spec value(map(), map()) :: map()
  def value(described, bind \\ %{}), do: realize(fixture(described, design(bind)))

  @doc "A fixture realized socketless at 700 × 450."
  @spec realize(map()) :: map()
  def realize(fixture), do: Host.value(fixture, context_opts: [size: @size, mode: :socketless])

  @doc "A realized flow's socketless markup, as a page with no JavaScript serves it."
  @spec render(map(), map()) :: String.t()
  def render(value, fixture), do: Host.render(value, fixture, mode: :socketless)
end
