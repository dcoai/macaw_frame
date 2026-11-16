defmodule Macaw.Draw.Shape.PercentileBand do
  @moduledoc """
  A median line with an inner and an outer band about it (spec/07 §14), copied from
  visualize's `Visualize.Shape.PercentileBand`: the standard reading of a distribution
  over time, `Macaw.Draw.Shape.Area` and `Macaw.Draw.Shape.Line` composed with a fixed
  output shape (visualize D-28).

  `x/2` and `median/2` are pixel accessors; `inner/2` and `outer/2` each take a `{lo, hi}`
  pair of pixel accessors, `nil` clearing the band. The quantiles come in as accessors over
  the data: none is computed here. `curve/2,3` and `defined/2` apply to all three paths.

      iex> alias Macaw.Draw.Shape.PercentileBand
      iex> PercentileBand.generate(PercentileBand.new(), [{0, 1}])
      %{outer: nil, inner: nil, median: nil}

  `generate_path/2` answers `%{outer:, inner:, median:}`: each band the area of its pair
  (`y0 = lo`, `y1 = hi`) and the median the line, under one curve and predicate, or `nil`
  when unset. `generate/2` writes each as path data. They are drawn outer, inner, median.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Area, Curve, Line}

  defstruct x: nil,
            median: nil,
            inner: nil,
            outer: nil,
            defined: nil,
            curve: :linear,
            curve_opts: []

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          x: (term() -> term()) | nil,
          median: (term() -> term()) | nil,
          inner: {(term() -> term()), (term() -> term())} | nil,
          outer: {(term() -> term()), (term() -> term())} | nil,
          defined: (term() -> term()) | nil,
          curve: Curve.curve_type(),
          curve_opts: keyword()
        }
  @typedoc "One entry per path, `nil` where the band or the median is unset."
  @type output(path) :: %{outer: path | nil, inner: path | nil, median: path | nil}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A percentile band with `x` from tuple element 0, nothing else set."
  @spec new() :: t()
  def new, do: %__MODULE__{x: &Accessor.first/1}

  @doc "Sets the x accessor: a function, a field, or a number."
  @spec x(t(), accessor()) :: t() | error
  def x(%__MODULE__{} = band, accessor), do: Accessor.put(band, :x, accessor)
  def x(_band, _accessor), do: Check.bad(:percentile_band)

  @doc "Sets the median accessor; `nil` clears it."
  @spec median(t(), accessor() | nil) :: t() | error
  def median(%__MODULE__{} = band, accessor), do: Accessor.put_or_clear(band, :median, accessor)
  def median(_band, _accessor), do: Check.bad(:percentile_band)

  @doc "Sets the inner band, a `{lo, hi}` pair of accessors; `nil` clears it."
  @spec inner(t(), {accessor(), accessor()} | nil) :: t() | error
  def inner(%__MODULE__{} = band, pair), do: put_pair(band, :inner, pair)
  def inner(_band, _pair), do: Check.bad(:percentile_band)

  @doc "Sets the outer band, a `{lo, hi}` pair of accessors; `nil` clears it."
  @spec outer(t(), {accessor(), accessor()} | nil) :: t() | error
  def outer(%__MODULE__{} = band, pair), do: put_pair(band, :outer, pair)
  def outer(_band, _pair), do: Check.bad(:percentile_band)

  @doc "Sets the `defined` predicate of every path (§1.2); `nil` clears it."
  @spec defined(t(), (term() -> term()) | nil) :: t() | error
  def defined(%__MODULE__{} = band, predicate), do: Accessor.put_predicate(band, predicate)
  def defined(_band, _predicate), do: Check.bad(:percentile_band)

  @doc "`curve(band, type, [])`."
  @spec curve(t(), term()) :: {:ok, t()} | error
  def curve(band, type), do: curve(band, type, [])

  @doc "Sets the curve of every path: `{:ok, band}` or `{:error, faults}` (§5.1)."
  @spec curve(t(), term(), keyword()) :: {:ok, t()} | error
  def curve(%__MODULE__{} = band, type, opts) do
    with {:ok, type, opts} <- Curve.check(type, opts),
         do: {:ok, %{band | curve: type, curve_opts: opts}}
  end

  def curve(_band, _type, _opts), do: Check.bad(:percentile_band)

  @doc "As `curve/3`, the band itself, raising `Macaw.Draw.Error` with its faults."
  @spec curve!(t(), term(), keyword()) :: t()
  def curve!(band, type, opts \\ []) do
    case curve(band, type, opts) do
      {:ok, band} -> band
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`%{outer:, inner:, median:}` of SVG path data, `nil` where unset."
  @spec generate(t(), [term()]) :: output(String.t()) | error
  def generate(band, data) do
    with %{} = paths <- generate_path(band, data) do
      Map.new(paths, fn
        {key, nil} -> {key, nil}
        {key, path} -> {key, Path.to_string(path)}
      end)
    end
  end

  @doc "`%{outer:, inner:, median:}` of `Macaw.Draw.IR.Path`, `nil` where unset."
  @spec generate_path(t(), [term()]) :: output(Path.t()) | error
  def generate_path(%__MODULE__{} = band, data) when is_list(data) do
    %{
      outer: area_path(band, band.outer, data),
      inner: area_path(band, band.inner, data),
      median: line_path(band, data)
    }
  end

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_band, _data), do: Check.bad(:percentile_band)

  defp area_path(_band, nil, _data), do: nil

  defp area_path(band, {lo, hi}, data) do
    area = %{
      Area.new()
      | x: band.x,
        x0: band.x,
        x1: band.x,
        y0: lo,
        y1: hi,
        defined: band.defined
    }

    Area.generate_path(%{area | curve: band.curve, curve_opts: band.curve_opts}, data)
  end

  defp line_path(%{median: nil}, _data), do: nil

  defp line_path(band, data) do
    line = %{Line.new() | x: band.x, y: band.median, defined: band.defined}
    Line.generate_path(%{line | curve: band.curve, curve_opts: band.curve_opts}, data)
  end

  defp put_pair(band, key, nil), do: Map.put(band, key, nil)

  defp put_pair(band, key, {lo, hi}) do
    case {Accessor.normalize(lo), Accessor.normalize(hi)} do
      {{:ok, lo}, {:ok, hi}} -> Map.put(band, key, {lo, hi})
      _bad -> {:error, [{[], {:type, :pair}}]}
    end
  end

  defp put_pair(_band, _key, _pair), do: {:error, [{[], {:type, :pair}}]}
end
