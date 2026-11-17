defmodule Macaw.Frame.Diagrams.Timeline do
  @moduledoc """
  `diagrams.timeline` (spec/13 §7.3): swimlanes over a time axis: each event a milestone in its period, in a layout frame over the `gantt` step. Its
  slots are `Macaw.Frame.TextForms.Timeline`'s: `events` (`t`, `label`, `period` opt), filled by a use site's text
  (`timeline` / `2026 : Launch`) or bound to sources.

      iex> Macaw.Frame.Diagrams.Timeline.id()
      "diagrams.timeline"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.timeline",
    doc:
      "A timeline: events as milestones along time in their periods, written as text or bound to data."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.Timeline, as: Form

  @doc """
  Its parameters (spec/13 §3, §7.3): the conventions a diagram takes, its margin leaving
  room right of the time axis's last tick for its label and a milestone at the end.
  """
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: Build.parameters("Timeline", [], %{top: 8, right: 80, bottom: 8, left: 8})

  @doc "Its slots: the text form's."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Build.slots(Build.form_design(Form, "timeline"))

  @doc "The fragment: the text form's design."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment, do: Form |> Build.form_design("timeline") |> Build.fragment(parameters())

  @doc "Its text form (spec/13 §7.3)."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: its title."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(%{meta: %{name: title}}) when is_binary(title), do: %{"title" => title}
  def text_bind(_design), do: %{}

  @doc "Its fixtures (spec/14 §1): a product's releases."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    text = """
    timeline
      title Releases
      section Early
        2024 : Prototype : First user
        2025-06 : Beta
      section Now
        2026-03-14 : Launch
                   : Press
    """

    [Build.fixture("diagrams.timeline", Form, text, %{"title" => "Releases"})]
  end
end
