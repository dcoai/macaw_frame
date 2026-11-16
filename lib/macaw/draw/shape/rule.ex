defmodule Macaw.Draw.Shape.Rule do
  @moduledoc """
  A vertical rule at a domain value, with an optional label (spec/07 §12), copied from
  visualize's `Visualize.Shape.Rule`: an instant (a deploy, an incident) inside the same
  scale and plot as the data.

  `x/2` yields a **domain** value that `scale/2` maps, any scale
  `Macaw.Draw.Scale.apply/2` takes; with no scale the value is a pixel. `new/0` reads
  each datum as its own value, so a list of bare values is valid data:

      iex> alias Macaw.Draw.Shape.Rule
      iex> [group] = Rule.generate(Rule.new(), [33])
      iex> [line] = group.children
      iex> {group.style, line.attrs}
      {%{class: "rule"}, %{x1: 33, y1: 0, x2: 33, y2: 100}}

  `generate/2` answers one `:group` per datum, `style: %{class: "rule"}`: a `:line` from
  `(px, y0)` to `(px, y1)` and, with a label, a `:text` right of the rule's upper end. A
  value the scale places nowhere draws nothing for its datum. The label is a function, an
  atom field, or a string; `nil` clears it.
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Annotation}

  defstruct x: nil, scale: nil, y0: 0, y1: 100, label: nil

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          x: (term() -> term()) | nil,
          scale: struct() | nil,
          y0: (term() -> term()) | number(),
          y1: (term() -> term()) | number(),
          label: (term() -> term()) | nil
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @line_style %{stroke: :current_color, stroke_width: 1}

  @doc "A rule reading each datum as its own x value, with extent `0` to `100`."
  @spec new() :: t()
  def new, do: %__MODULE__{x: &Accessor.identity/1}

  for {key, what} <- [
        x: "domain value",
        y0: "first vertical extent",
        y1: "second vertical extent"
      ] do
    @doc "Sets the #{what} accessor: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = rule, accessor),
      do: Accessor.put(rule, unquote(key), accessor)

    def unquote(key)(_rule, _accessor), do: Check.bad(:rule)
  end

  @doc "Sets the x scale the values map through; `nil` means the values are pixels."
  @spec scale(t(), struct() | nil) :: t() | error
  def scale(%__MODULE__{} = rule, scale), do: Annotation.put_scale(rule, scale)
  def scale(_rule, _scale), do: Check.bad(:rule)

  @doc "Sets the label: a function, an atom field, or a string; `nil` clears it."
  @spec label(t(), term()) :: t() | error
  def label(%__MODULE__{} = rule, label), do: Accessor.put_styled(rule, :label, label, :label)
  def label(_rule, _label), do: Check.bad(:rule)

  @doc "One `:group` element per drawn datum: the line, then the label when there is one."
  @spec generate(t(), [term()]) :: [Element.t()] | error
  def generate(%__MODULE__{} = rule, data) when is_list(data) do
    for d <- data, {px, y0, y1} <- [place(rule, d)] do
      line = Element.line(px, y0, px, y1, @line_style)

      Element.group([line | Annotation.label(rule.label, d, px, min(y0, y1))],
        style: %{class: "rule"}
      )
    end
  end

  def generate(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate(_rule, _data), do: Check.bad(:rule)

  defp place(rule, d) do
    case {Annotation.position(rule.scale, rule.x.(d)), Accessor.read(rule.y0, d),
          Accessor.read(rule.y1, d)} do
      {px, y0, y1} = placed when is_number(px) and is_number(y0) and is_number(y1) -> placed
      _unplaced -> nil
    end
  end
end
