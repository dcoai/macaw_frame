defmodule Macaw.Frame.Diagrams.Flowchart do
  @moduledoc """
  `diagrams.flowchart` (spec/13 §7.3): a layered DAG with routed edges in a layout frame,
  its nodes drawn by the `node` kind and its edges by the `edge` kind over the `layered`
  step, in the rank direction its `direction` parameter names. Its slots are
  `Macaw.Frame.TextForms.Flowchart`'s: `nodes` (`id`, `label`, `shape` opt, `group` opt),
  `edges` (`source`, `target`, `label`, `head`, `tail`, `line`, each opt but the ends)
  and `groups` (subgraphs: `id`, `label`, `parent` opt), filled by a use site's text
  (`flowchart LR` / `A[Label] --> B{Choice}`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Flowchart.id()
      "diagrams.flowchart"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.flowchart",
    doc: "A flowchart: nodes in ranks joined by routed edges, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Flowchart, as: Form

  @directions %{"TB" => "tb", "LR" => "lr", "BT" => "bt", "RL" => "rl"}

  @doc "Its parameters (spec/13 §3, §7.3): the conventions and `direction`."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    Build.parameters("Flowchart", [
      param("direction", {:enum, ["TB", "LR", "BT", "RL"]}, "TB", "the rank direction")
    ])
  end

  @doc "Its slots: the flowchart text form's `nodes`, `edges` and `groups`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "flowchart"))

  @doc "The fragment: the text form's design, its direction a parameter."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    Form
    |> Build.form_design("flowchart")
    |> Build.fragment(parameters(), fn layers ->
      Build.steps(layers, "layered", &Map.put(&1, "direction", choose("direction", @directions)))
    end)
  end

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: its header's direction."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(%{layers: [%{data: %{steps: [%{"direction" => d} | _]}} | _]}) do
    case Enum.find(@directions, fn {_word, step} -> step == d end) do
      {word, _step} -> %{"direction" => word}
      nil -> %{}
    end
  end

  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): a release flow left to right."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    flowchart LR
      A([Start]) --> B{Ready?}
      B -->|yes| C[Ship]
      B -.->|no| D[(Backlog)]
      D --> B
      subgraph ops [Operations]
        C --> E((Done))
      end
    """

    [
      Build.fixture("diagrams.flowchart", Form, text, %{
        "title" => "Release flow",
        "direction" => "LR"
      })
    ]
  end
end
