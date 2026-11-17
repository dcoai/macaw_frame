defmodule Macaw.Frame.Diagrams.Build do
  @moduledoc false
  # What every diagram fragment is written with (spec/13 §7.3): a diagram fragment is its
  # text form's design, so one fragment draws a diagram from its text or from data.
  #
  # - `form_design/2`: the design the form reads a text of no statement into, its slots'
  #   static rows dropped: the layers, the slots and their fields exactly as the form
  #   writes them, so a use site's text fills the same slots a source could;
  # - `fragment/3`: that design with §3's meta, its parameters as variables, the frame's
  #   margin and the title label, and the changes a diagram makes to it (its parameters
  #   placed in the layers' steps);
  # - `slots/1`: the catalog slots (`slots/0`) of the form's slot nodes, each field a role
  #   of the field's declared type, identity and optional as the node says;
  # - `fixture/4`: a fixture whose slots are a text's rows delivered as a source would,
  #   each field bound by its own name, so the same rows drawn from sources and from the
  #   text are one picture.

  import Macaw.Frame.Catalog.Build

  @doc false
  # The form's design of a text of no statement after `header`, without static rows.
  @spec form_design(module(), String.t()) :: map()
  def form_design(form, header) do
    {:ok, design, _map} = form.parse(header, [])

    %{
      design
      | slots: Map.new(design.slots, fn {slot, node} -> {slot, Map.delete(node, :rows)} end)
    }
  end

  @doc false
  # The diagram's fragment: the form's design with the conventions every fragment shares
  # (meta, vars, the frame's margin, the title label) and `changes` applied to its layers.
  @spec fragment(map(), [{String.t(), map()}], (list() -> list())) :: map()
  def fragment(design, parameters, changes \\ & &1) do
    design
    |> Map.put(:meta, meta())
    |> Map.put(:vars, vars(parameters))
    |> Map.update!(:frames, fn frames ->
      Map.new(frames, fn {name, frame} -> {name, Map.put(frame, :margin, var("margin"))} end)
    end)
    |> Map.update!(:layers, changes)
    |> Map.put(:labels, [title_label()])
  end

  @doc false
  # The parameters every diagram takes (spec/13 §3, §7.3): title, description, show_title
  # and margin (`margin`, none by default), the diagram's own after them. A diagram draws
  # no legend.
  @spec parameters(String.t(), [{String.t(), map()}], map()) :: [{String.t(), map()}]
  def parameters(kind_word, own, margin \\ zero_margin()) do
    [
      param("title", :text, kind_word, "the accessible name, and the title label when shown"),
      param("description", :text, "", "the accessible description, before the summary"),
      param("show_title", :boolean, false, "draw the title as a label at the title anchor"),
      param("margin", :margin, margin, "the frame's margin")
    ] ++ own
  end

  @doc false
  # The catalog slots of a design's slot nodes.
  @spec slots(map(), %{String.t() => String.t()}) :: %{String.t() => map()}
  def slots(design, docs \\ %{}) do
    Map.new(design.slots, fn {slot, node} ->
      optional = Map.get(node, :optional, [])

      identity =
        for {field, facts} <- Map.get(node, :requires, %{}), :identity in facts, do: field

      roles =
        Map.new(node.fields, fn field ->
          {field,
           role(Map.get(node.types, field, :text),
             identity: field in identity,
             optional: field in optional
           )}
        end)

      {slot, %{requires: roles, doc: Map.get(docs, slot, "one row per #{slot_noun(slot)}")}}
    end)
  end

  defp slot_noun(slot), do: String.trim_trailing(slot, "s")

  @doc false
  # Each layer's steps with `fun` applied to every step of op `op`.
  @spec steps([map()], String.t(), (map() -> map())) :: [map()]
  def steps(layers, op, fun) do
    Enum.map(layers, fn
      %{data: %{steps: steps} = data} = layer ->
        %{
          layer
          | data: %{data | steps: Enum.map(steps, &if(&1["op"] == op, do: fun.(&1), else: &1))}
        }

      layer ->
        layer
    end)
  end

  @doc false
  # A fixture of `text` read by `form`, its rows delivered per slot under the schema the
  # slot's node declares, with `bind` (its parameters, those the text sets among them).
  @spec fixture(String.t(), module(), String.t(), map()) :: map()
  def fixture(name, form, text, bind) do
    {:ok, design, _map} = form.parse(text, [])

    slots =
      Map.new(design.slots, fn {slot, node} ->
        {slot, {Macaw.Frame.Read.described(node), node.rows}}
      end)

    bindings =
      Map.new(design.slots, fn {slot, node} -> {slot, Map.new(node.fields, &{&1, &1})} end)

    fixture(name, bind: bind, slots: slots, bindings: bindings)
    |> Map.put(:text, text)
  end
end
