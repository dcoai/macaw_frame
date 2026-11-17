defmodule Macaw.Frame.Diagrams.Sequence do
  @moduledoc """
  `diagrams.sequence` (spec/13 §7.3): sequence lanes: participants as vertical lanes, messages down them in order, in a layout frame over the `sequence` step. Its
  slots are `Macaw.Frame.TextForms.Sequence`'s: `nodes` (participants: `id`, `label`, `shape` opt) and `messages` (`from`, `to`, `label`, `kind`, `activate`, `deactivate`: messages, notes and activations in order), filled by a use site's text
  (`sequenceDiagram` / `A->>B: text`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Sequence.id()
      "diagrams.sequence"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.sequence",
    doc:
      "A sequence diagram: participants as lifelines and their messages in order, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Sequence, as: Form

  @doc "Its parameters (spec/13 §3, §7.3): the conventions a diagram takes."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: Build.parameters("Sequence diagram", [])

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "sequenceDiagram"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("sequenceDiagram") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: none, its header names no parameter."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): an order lookup."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    sequenceDiagram
      participant C as Client
      participant API
      participant DB as Database
      C->>+API: GET /orders
      API->>+DB: select orders
      DB-->>-API: 12 rows
      API-->>-C: 200
      Note over C,API: cached for 60 s
    """

    [Build.fixture("diagrams.sequence", Form, text, %{"title" => "Order lookup"})]
  end
end
