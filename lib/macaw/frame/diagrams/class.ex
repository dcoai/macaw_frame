defmodule Macaw.Frame.Diagrams.Class do
  @moduledoc """
  `diagrams.class` (spec/13 §7.3): a layered DAG of compartmented class nodes joined by relations, in a layout frame over the `layered` step. Its
  slots are `Macaw.Frame.TextForms.Class`'s: `nodes` (`id`, `label` holding the members' lines, `shape` opt, `group` opt), `edges` (`source`, `target`, `label`, `head`, `tail`, `line`, each opt but the ends) and `members` (`node`, `text`, `visibility` opt, `kind` opt), filled by a use site's text
  (`classDiagram` / `A <|-- B`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Class.id()
      "diagrams.class"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.class",
    doc:
      "A class diagram: classes as compartmented boxes joined by their relations, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Class, as: Form

  @doc "Its parameters (spec/13 §3, §7.3): the conventions a diagram takes."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: Build.parameters("Class diagram", [])

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "classDiagram"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("classDiagram") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: none, its header names no parameter."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): a pond's animals."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    classDiagram
      class Animal {
        +String name
        +move(int) void
      }
      Animal <|-- Duck : is a
      Animal <|-- Frog
      Duck : +swim()
      Pond *-- Duck
      Pond o.. Frog
    """

    [Build.fixture("diagrams.class", Form, text, %{"title" => "Pond animals"})]
  end
end
