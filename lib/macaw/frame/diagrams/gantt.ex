defmodule Macaw.Frame.Diagrams.Gantt do
  @moduledoc """
  `diagrams.gantt` (spec/13 §7.3): a Gantt time grid over swimlanes: tasks as bars in their sections, milestones as diamonds, dependencies routed, in a layout frame over the `gantt` step. Its
  slots are `Macaw.Frame.TextForms.Gantt`'s: `tasks` (`id`, `label`, `section`, `from`, `to`, `duration`, `after`, `state`, each opt but the label), filled by a use site's text
  (`gantt` / `section A` / `Task :a1, 2026-01-01, 3d`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Gantt.id()
      "diagrams.gantt"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.gantt",
    doc:
      "A Gantt chart: tasks as bars against time in their sections, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Gantt, as: Form

  @doc """
  Its parameters (spec/13 §3, §7.3): the conventions a diagram takes, its margin leaving
  room right of the time axis's last tick for its label and a milestone at the end.
  """
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters,
    do: Build.parameters("Gantt chart", [], %{top: 8, right: 48, bottom: 8, left: 8})

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "gantt"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("gantt") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: its title."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(%{meta: %{name: title}}) when is_binary(title), do: %{"title" => title}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): a release plan."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    gantt
      title Release
      dateFormat YYYY-MM-DD
      section Plan
        Design :done, a1, 2026-01-05, 4d
        Review :a2, after a1, 2d
      section Build
        Build :crit, b1, after a2, 2026-01-20
        Test :b2, after b1, 3d
        Ship :milestone, m1, after b2, 0d
    """

    [Build.fixture("diagrams.gantt", Form, text, %{"title" => "Release"})]
  end
end
