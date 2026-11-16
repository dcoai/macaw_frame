defmodule Macaw.Draw.Shape.Rose do
  @moduledoc """
  One sector per datum about its angle (spec/07 §15), copied from visualize's
  `Visualize.Shape.Rose`: a wind rose, a compass rose, an hour-of-day clock.

  `angle/2` and `width/2` are in the domain units of the radial scale given to `scale/2`
  (radians without one): the sector runs from `apply(scale, angle − width/2)` to
  `apply(scale, angle + width/2)`. Over a `Macaw.Draw.Scale.Band` the angle is a category
  and the sector its band, from the band's start through `bandwidth/1`, and `width` is not
  read. The radii are pixel accessors; `pad_angle/2` is `Macaw.Draw.Shape.Arc`'s.

      iex> alias Macaw.Draw.Shape.Rose
      iex> Rose.span(nil, 1.0, 0.5)
      {0.75, 1.25}

  `generate_path/2` answers one path per datum in data order, `Macaw.Draw.Shape.Arc`'s
  path for that datum's radii, span and pad; a datum with no span draws the empty path, so
  the list stays one path a datum.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.Band, as: BandScale
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Annotation, Arc}

  defstruct angle: nil, width: 1, scale: nil, inner_radius: 0, outer_radius: nil, pad_angle: 0

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          angle: (term() -> term()) | nil,
          width: (term() -> term()) | number(),
          scale: struct() | nil,
          inner_radius: (term() -> term()) | number(),
          outer_radius: (term() -> term()) | nil,
          pad_angle: (term() -> term()) | number()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A rose reading tuple elements 0 and 1 as angle and outer radius, width 1."
  @spec new() :: t()
  def new, do: %__MODULE__{angle: &Accessor.first/1, outer_radius: &Accessor.second/1}

  for {key, what} <- [
        angle: "sector center, in the scale's domain units,",
        width: "sector width, in the scale's domain units,",
        inner_radius: "inner radius, in pixels,",
        outer_radius: "outer radius, in pixels,",
        pad_angle: "pad angle, in radians,"
      ] do
    @doc "Sets the #{what} accessor: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = rose, accessor),
      do: Accessor.put(rose, unquote(key), accessor)

    def unquote(key)(_rose, _accessor), do: Check.bad(:rose)
  end

  @doc "Sets the radial scale the angles map through; `nil` means radians."
  @spec scale(t(), struct() | nil) :: t() | error
  def scale(%__MODULE__{} = rose, scale), do: Annotation.put_scale(rose, scale)
  def scale(_rose, _scale), do: Check.bad(:rose)

  @doc "One SVG path data string per datum."
  @spec generate(t(), [term()]) :: [String.t()] | error
  def generate(rose, data) do
    with paths when is_list(paths) <- generate_path(rose, data),
         do: Enum.map(paths, &Path.to_string/1)
  end

  @doc "One `Macaw.Draw.IR.Path` per datum, the empty path for a datum with no span."
  @spec generate_path(t(), [term()]) :: [Path.t()] | error
  def generate_path(%__MODULE__{} = rose, data) when is_list(data) do
    Enum.map(data, fn d ->
      case span(rose.scale, call(rose.angle, d), call(rose.width, d)) do
        {a0, a1} ->
          arc = %{
            Arc.new()
            | inner_radius: rose.inner_radius,
              outer_radius: rose.outer_radius,
              start_angle: fn _d -> a0 end,
              end_angle: fn _d -> a1 end,
              pad_angle: rose.pad_angle
          }

          Arc.generate_path(arc, d)

        nil ->
          Path.new()
      end
    end)
  end

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_rose, _data), do: Check.bad(:rose)

  defp call(fun, d) when is_function(fun, 1), do: fun.(d)
  defp call(value, _d), do: value

  @doc """
  A sector's sweep, `{start, end}` in radians, or `nil` when the datum does not place: a
  category off a band scale's domain, an angle or width that is not a number over any
  other scale, or a scale that answers something other than a number.
  """
  @spec span(struct() | nil, term(), term()) :: {number(), number()} | nil
  def span(%BandScale{} = scale, center, _width) do
    case Scale.apply(scale, center) do
      start when is_number(start) -> {start, start + BandScale.bandwidth(scale)}
      _unplaced -> nil
    end
  end

  def span(scale, center, width) when is_number(center) and is_number(width) do
    if is_nil(scale) or Annotation.scale?(scale) do
      half = width / 2

      case {Annotation.position(scale, center - half), Annotation.position(scale, center + half)} do
        {a0, a1} when is_number(a0) and is_number(a1) -> {a0, a1}
        _unplaced -> nil
      end
    end
  end

  def span(_scale, _center, _width), do: nil
end
