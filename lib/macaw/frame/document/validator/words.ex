defmodule Macaw.Frame.Document.Validator.Words do
  @moduledoc false
  # The frame document's own reasons in words (spec/02 §10.2), for `Macaw.Base.Fault`'s
  # `words:`. `all/0` is what every formatter of a design's faults passes: layers' own
  # reasons first (`Macaw.Layers.Words`), so a reason layers words reads one way whatever
  # the type; then this type's (`words/1`, `nil` for a reason it doesn't word); then base's
  # general words; and last a generic sentence naming the term, for a reason none words.
  # Every reason this type produces has words.

  @doc false
  @spec all() :: [Macaw.Base.Fault.words(), ...]
  def all,
    do: [&Macaw.Layers.Words.words/1, &words/1, &Macaw.Base.Fault.general/1, &at_fault/1]

  @doc false
  @spec sentence(term()) :: String.t()
  def sentence(reason), do: Macaw.Base.Fault.words(reason, words: all())

  @doc false
  @spec words(term()) :: String.t() | nil
  def words({:undeclared, kind, name}), do: "names #{kind} #{show(name)}, which nothing declares"
  def words({:unknown, :layer, name}), do: "no registered layer kind is named #{show(name)}"

  def words({:unknown, :coordinates, name}),
    do: "no registered coordinate model is named #{show(name)}"

  def words({:unknown, :transform, name}), do: "no registered operation is named #{show(name)}"
  def words({:unknown, :text_form, name}), do: "no registered text form is named #{show(name)}"
  def words({:no_text_form, id}), do: "is a text where #{show(id)} has no text form"
  def words({:cycle, :scale, name}), do: "the adoption of scale #{show(name)} returns to itself"
  def words({:weight, key}), do: "every #{key} weight must be positive"
  def words(:both), do: "gives both a box and a cell"
  def words(:outside), do: "places the frame outside the layout grid"
  def words({:invalid_for, what}), do: "is not read by #{show(what)}"
  def words({:ref_kind, wanted, given}), do: "is an id of a #{given} where a #{wanted} is wanted"
  def words(:cycle), do: "reaches itself through its references"
  def words(:conflict), do: "is declared differently by two fragments"

  def words({:color_map, kind}),
    do: "a map of colors is a range of an ordinal scale, not of #{kind}"

  def words({:polarity, :range}), do: "a polarity needs a ramp range"
  def words({:ramp, :kind}), do: "a ramp is no range of this scale's kind"

  def words({:zone, name, reason}),
    do: "the time zone #{show(name)} cannot be shown (#{show(reason)})"

  def words({:brush, what, kind}),
    do: "a brush needs a cartesian frame with a linear or time x (#{what}: #{show(kind)})"

  def words({:zoom, what, kind}),
    do: "a zoom needs a cartesian frame with a linear or time x (#{what}: #{show(kind)})"

  def words({:pan, :model, kind}), do: "a pan needs a geographic frame, not #{show(kind)}"

  def words({:feeds_domain, scale, n}),
    do: "the constant #{show(n)} feeds the inferred domain of #{show(scale)}"

  def words({:outside_domain, scale, what}),
    do: "#{show(what)} is outside the declared domain of #{show(scale)}"

  def words({:unit, code, reason}), do: "the unit #{show(code)} does not read (#{show(reason)})"

  def words({:quantity, quantity, code}),
    do: "the unit #{show(code)} does not measure #{quantity}"

  def words({:no_box, key}), do: "#{key} in pct has no box to be a share of"
  def words({:no_unit, key}), do: "#{key} takes no unit"
  def words(:negative), do: "must not be negative"

  def words({:arity, :generator, name, n}),
    do: "the generator #{show(name)} takes no #{n} arguments"

  def words({:type, :generator}), do: "is no generator call"
  def words({:template, reason}), do: "the text does not read (#{show(reason)})"
  def words({:unresolved, :var, name}), do: "the variable #{show(name)} has no value"
  def words({:var_binding, name}), do: "the variable #{show(name)} is bound to another variable"

  def words({:undeclared_field, slot, field}),
    do: "slot #{show(slot)} has no field #{show(field)}"

  def words({:no_schema, slot}), do: "slot #{show(slot)} has no schema to read facts from"

  def words({:missing_attribute, slot, field, key}),
    do: "the schema of slot #{show(slot)} gives field #{show(field)} no #{key}"

  def words({:schema_type, field, declared, described}),
    do: "field #{show(field)} is declared #{declared} and described #{described}"

  def words({:uncovered, field, missing}),
    do: "the mapping by #{show(field)} misses #{show(missing)}"

  def words({:reserved, :event, name}), do: "the event name #{show(name)} is the Frame's own"
  def words({:same_name, :event}), do: "the context event is the event"

  def words({:literal_color, _value}),
    do: "a literal color is not allowed under the :roles profile"

  def words({:unsafe, kind}), do: "is not a safe #{kind}"
  def words({:url, reason}), do: "the URL is refused (#{show(reason)})"
  def words({:unknown_theme, name}), do: "no theme is named #{show(name)}"
  def words({:limit, name, max, given}), do: "#{given} is over the #{name} limit of #{max}"
  def words({:needs, need}), do: "needs the #{need} context"
  def words({:no_step, from}), do: "no migration leads from version #{show(from)}"
  def words({:contract, message}), do: "breaks the theme's contract: #{message}"
  def words({:not_bindable, name}), do: "#{show(name)} cannot be bound to state"
  def words(:bindable_without_default), do: "a variable bound to state needs a default"

  def words({:at, path, reason}),
    do: Macaw.Base.Fault.format({path, reason}, root: "design", words: all())

  def words(_reason), do: nil

  defp at_fault(reason), do: "is at fault: #{inspect(reason)}"

  defp show(name) when is_binary(name), do: inspect(name)
  defp show(term), do: inspect(term)
end
