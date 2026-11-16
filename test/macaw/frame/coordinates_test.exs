defmodule Macaw.Frame.CoordinatesTest do
  # The coordinate-model behavior (spec/03 §1): the registry, unknown models, the realized
  # model's reuse and the frame's box.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Coordinates
  alias Macaw.Frame.Document.Validator
  alias Macaw.Frame.Test.{Inputs, Models}

  defp grid, do: Coordinates.registry([Models])

  # coords-registry-rule
  @tag verifies: ["spec/03-coordinates.md#coords-registry-rule"]
  test "the registry holds the five models of macaw_frame's package and the models of the packages listed and no others; a second module naming a model is a fault at build naming both; fetch resolves a name by spelling",
    do: coords_registry_rule()

  defp coords_registry_rule do
    {:ok, own} = Coordinates.registry([])
    {:ok, listed} = grid()
    own_names = Coordinates.names(own)

    assert own_names ==
             Enum.sort(
               for m <- Macaw.Frame.Package.__members__(),
                   Coordinates.model?(m),
                   do: Atom.to_string(m.name())
             )

    assert Coordinates.names(listed) == Enum.sort(["grid" | own_names])
    # A merely loaded module is no member.
    refute "twin" in Coordinates.names(listed)

    assert {:error, [{[:coordinates, "grid"], {:named_twice, Models.Twin, Models.Grid}}]} =
             Coordinates.registry([Models, Models.Twins])

    assert {:error, [{[Enum], :not_a_package}]} = Coordinates.registry([Enum])
    assert {:error, [{[:packages], {:type, :list}}]} = Coordinates.registry(:nope)

    assert Coordinates.fetch(listed, :grid) == {:ok, Models.Grid}
    assert Coordinates.fetch(listed, "grid") == {:ok, Models.Grid}
    assert Coordinates.fetch(listed, "Grid") == :error
    assert Coordinates.fetch(listed, 7) == :error
  end

  # coords-unknown-model
  @tag verifies: ["spec/03-coordinates.md#coords-unknown-model"]
  test "a frame naming a model the registry lacks is refused at validation with {:unknown, :coordinates, name} at the frame's kind, and nothing renders",
    do: coords_unknown_model()

  defp coords_unknown_model do
    {:ok, registry} = grid()
    design = %{frames: %{"main" => %{kind: "radar"}}}

    assert {:error, [{[:frames, "main", :kind], {:unknown, :coordinates, "radar"}}]} =
             Validator.validate(design, models: registry)

    assert {:error, [{[:frames, "main", :kind], {:unknown, :coordinates, "radar"}}]} =
             Coordinates.realize(registry, design.frames["main"], %{}, name: "main")
  end

  # coords-model-reuse
  @tag verifies: ["spec/03-coordinates.md#coords-model-reuse"]
  test "a delivery to a slot no inferring scale, fit or layout reads leaves the realized model unchanged and realizes nothing; a model whose scales are all fixed realizes them once per document change, counted by realizations",
    do: coords_model_reuse()

  defp coords_model_reuse do
    layers = [
      Inputs.layer("line", %{"x" => "t"}, [{"t", :number, [1, 2]}], slot: "inferred"),
      Inputs.layer("line", %{"y" => "v"}, [{"v", :number, [1, 2]}], slot: "fixed")
    ]

    frame = %{
      kind: "grid",
      scales: %{"step" => %{kind: :linear}, "lane" => %{kind: :linear, domain: [0, 9]}}
    }

    inputs = Inputs.inputs(layers)
    {:ok, model} = Models.Grid.realize(frame, inputs, name: "main")
    assert model.reads == ["inferred"]
    assert model.realized == ["lane", "step"]

    # A delivery to a slot no inferring scale reads: the same model, nothing realized.
    assert {:ok, ^model} =
             Coordinates.refresh(model, {:delivery, "fixed"}, frame, inputs, name: "main")

    assert {:ok, ^model} = Coordinates.refresh(model, :render, frame, inputs, name: "main")

    # A delivery it reads realizes again, the fixed scale reused.
    {:ok, again} =
      Coordinates.refresh(model, {:delivery, "inferred"}, frame, inputs, name: "main")

    assert again.realized == ["step"]
    assert again.scales["lane"] == model.scales["lane"]

    # A document change realizes the fixed scale once more.
    changed = put_in(frame, [:scales, "lane", :domain], [0, 5])

    {:ok, third} =
      Coordinates.refresh(again, {:delivery, "inferred"}, changed, inputs, name: "main")

    assert third.realized == ["lane", "step"]

    assert {:error, _} = Coordinates.refresh(model, :nope, frame, inputs, [])
    assert {:error, _} = Coordinates.refresh(:model, :init, frame, inputs, [])
  end

  # coords-box-rule
  @tag verifies: ["spec/03-coordinates.md#coords-box-rule"]
  test "a frame's box is its fractions of the size; a cell resolves through normalized weights with the gap taken from the cells; equal weights in two scales give one layout; z orders frames with ties by name; the same design at two sizes draws identical furniture text and two plots",
    do: coords_box_rule()

  defp coords_box_rule do
    assert Coordinates.box_of(%{}, nil, {600, 400}) == {:ok, [0, 0, 1, 1]}

    assert Coordinates.box_of(%{box: [0.5, 0, 0.5, 1]}, nil, {600, 400}) ==
             {:ok, [0.5, 0, 0.5, 1]}

    grid = %{columns: [3, 1], rows: [1, 1], gap: 20}
    {:ok, [x, y, w, h]} = Coordinates.box_of(%{cell: [0, 1]}, grid, {800, 400})
    assert {x, y} == {0.0, 0.5 + 10 / 400}
    assert_in_delta w, 0.75 - 10 / 800, 1.0e-12
    assert_in_delta h, 0.5 - 10 / 400, 1.0e-12

    assert Coordinates.box_of(%{cell: [0, 0], span: [2, 1]}, grid, {800, 400}) ==
             Coordinates.box_of(
               %{cell: [0, 0], span: [2, 1]},
               %{grid | columns: [6, 2]},
               {800, 400}
             )

    assert Coordinates.box_of(%{cell: [0, 0]}, %{columns: [1, 1]}, {600, 400}) ==
             Coordinates.box_of(%{cell: [0, 0]}, %{columns: [7, 7]}, {600, 400})

    assert {:error, [{[:cell], :outside}]} = Coordinates.box_of(%{cell: [2, 0]}, grid, {800, 400})
    assert {:error, _} = Coordinates.box_of(%{box: :wide}, nil, {600, 400})
    assert {:error, _} = Coordinates.box_of(%{}, nil, {0, 400})

    assert Coordinates.order(%{"b" => %{z: 1}, "a" => %{z: 1}, "c" => %{}, "d" => %{z: -1}}) == [
             "d",
             "c",
             "a",
             "b"
           ]

    # Margins are pixels: the plot flexes with the size.
    frame = %{
      kind: "grid",
      margin: %{top: 10, right: 10, bottom: 10, left: 10},
      box: [0, 0, 0.5, 1]
    }

    {:ok, small} = Models.Grid.realize(frame, %{}, size: {400, 200})
    {:ok, large} = Models.Grid.realize(frame, %{}, size: {800, 400})
    assert small.plot == %{width: 180.0, height: 180}
    assert large.plot == %{width: 380.0, height: 380}
    assert small.margin == large.margin

    # The same design at two sizes: identical furniture text, at the same font size, over
    # two plots.
    design =
      Map.merge(frame, %{
        scales: %{"step" => %{kind: :linear, domain: [0, 10]}},
        axes: [%{scale: "step", side: :bottom, ticks: 5}]
      })

    {:ok, small} = Models.Grid.realize(design, %{}, size: {400, 200})
    {:ok, large} = Models.Grid.realize(design, %{}, size: {800, 400})
    {:ok, a} = Models.Grid.furniture(small, labels: [%{anchor: :title, text: "Title"}])
    {:ok, b} = Models.Grid.furniture(large, labels: [%{anchor: :title, text: "Title"}])
    assert texts(a) == texts(b)
    assert small.plot != large.plot
  end

  defp texts(elements) when is_list(elements), do: Enum.flat_map(elements, &texts/1)

  defp texts(%Macaw.Draw.IR.Element{type: :text, content: c, style: style}),
    do: [{c, Map.get(style, :font_size)}]

  defp texts(%Macaw.Draw.IR.Element{children: children, style: style}),
    do: Enum.map(texts(children), fn {c, size} -> {c, size || Map.get(style, :font_size)} end)
end
