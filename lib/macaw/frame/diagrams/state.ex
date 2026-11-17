defmodule Macaw.Frame.Diagrams.State do
  @moduledoc """
  `diagrams.state` (spec/13 §7.3): a layered DAG of states with start and end pseudo-states, composite states as groups, in a layout frame over the `layered` step. Its
  slots are `Macaw.Frame.TextForms.State`'s: `nodes` (`id`, `label`, `shape` opt, `group` opt), `edges` (`source`, `target`, `label`, `head`, `tail`, `line`, each opt but the ends) and `groups` (composite states: `id`, `label`, `parent` opt), filled by a use site's text
  (`stateDiagram` / `[*] --> Idle`) or bound to sources.

      iex> Macaw.Frame.Diagrams.State.id()
      "diagrams.state"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.state",
    doc:
      "A state diagram: states in ranks joined by transitions, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.State, as: Form

  @doc "Its parameters (spec/13 §3, §7.3): the conventions a diagram takes."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: Build.parameters("State diagram", [])

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "stateDiagram"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("stateDiagram") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: none, its header names no parameter."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): a job's states."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    stateDiagram
      [*] --> Idle
      Idle --> Running : start
      state "Waiting for work" as Waiting
      Running --> Waiting : drain
      state Running {
        [*] --> Busy
        Busy --> [*]
      }
      Waiting --> Idle : wake
      Waiting --> [*]
    """

    [Build.fixture("diagrams.state", Form, text, %{"title" => "Job states"})]
  end
end
