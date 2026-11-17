defmodule Macaw.Frame.Diagrams.Er do
  @moduledoc """
  `diagrams.er` (spec/13 §7.3): a layered DAG of entities joined by relations with crow's-foot ends, in a layout frame over the `layered` step. Its
  slots are `Macaw.Frame.TextForms.Er`'s: `nodes` (`id`, `label` holding the attributes' lines, `shape` opt, `group` opt), `edges` (`source`, `target`, `label`, `head`, `tail`, `line`, each opt but the ends) and `attributes` (`entity`, `name`, `type`, `key` opt), filled by a use site's text
  (`erDiagram` / `A ||--o{ B : has`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Er.id()
      "diagrams.er"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.er",
    doc:
      "An ER diagram: entities with their attributes joined by crow's-foot relations, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Er, as: Form

  @doc "Its parameters (spec/13 §3, §7.3): the conventions a diagram takes."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: Build.parameters("ER diagram", [])

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "erDiagram"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("erDiagram") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: none, its header names no parameter."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): an order book."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    erDiagram
      CUSTOMER ||--o{ ORDER : places
      ORDER ||--|{ LINE_ITEM : contains
      PRODUCT ||--o{ LINE_ITEM : "ordered in"
      CUSTOMER {
        string name PK
        string email UK
      }
      ORDER {
        int id PK
        date placed
      }
    """

    [Build.fixture("diagrams.er", Form, text, %{"title" => "Order book"})]
  end
end
