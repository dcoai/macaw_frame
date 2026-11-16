defmodule Macaw.Draw.IR.Transform do
  @moduledoc """
  A node's transform (spec/10 §1.3), copied from visualize's `Visualize.IR.Transform`:
  `%Macaw.Draw.IR.Transform{operations}`, applied left to right as SVG composes them.

  An operation is `{:translate, x, y}`, `{:rotate, a}`, `{:rotate, a, cx, cy}`,
  `{:scale, sx, sy}`, `{:skew_x, a}`, `{:skew_y, a}` or `{:matrix, a, b, c, d, e, f}`,
  angles in degrees. `to_matrix/1` folds them into one affine matrix, `M = Op₁ · … · Opₙ`;
  `to_string/1` writes the `transform` attribute, every number through
  `Macaw.Draw.IR.Path.format_number/1`, a uniform scale as `scale(s)`.

      iex> alias Macaw.Draw.IR.Transform
      iex> Transform.new() |> Transform.translate(100, 50) |> Transform.rotate(45) |> Transform.scale(2) |> Transform.to_string()
      "translate(100,50) rotate(45) scale(2)"

  An operation of no shape above, in a transform built by hand, is the fault
  `{[:operations, i], {:bad_transform, op}}` of `to_matrix/1` and `to_string/1`.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check

  defstruct operations: []

  @typedoc "One transform operation (spec/10 §1.3)."
  @type operation ::
          {:translate, number(), number()}
          | {:rotate, number()}
          | {:rotate, number(), number(), number()}
          | {:scale, number(), number()}
          | {:skew_x, number()}
          | {:skew_y, number()}
          | {:matrix, number(), number(), number(), number(), number(), number()}

  @type t :: %__MODULE__{operations: [operation()]}

  @typedoc """
  An affine matrix `{a, b, c, d, e, f}` for `[a c e; b d f; 0 0 1]`: a point maps as
  `x' = a·x + c·y + e`, `y' = b·x + d·y + f`.
  """
  @type matrix :: {number(), number(), number(), number(), number(), number()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @transform {:struct, __MODULE__, :transform}

  @doc "An empty transform."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "A translation by `(x, y)`."
  @spec translate(number(), number()) :: t() | error
  def translate(x, y) when is_number(x) and is_number(y), do: translate(new(), x, y)
  def translate(x, y), do: Check.numbers([x, y])

  @doc "The transform followed by a translation by `(x, y)`."
  @spec translate(t(), number(), number()) :: t() | error
  def translate(%__MODULE__{} = t, x, y) when is_number(x) and is_number(y),
    do: push(t, {:translate, x, y})

  def translate(t, x, y), do: Check.types([{t, @transform}, {x, :number}, {y, :number}])

  @doc "A rotation by `angle` degrees about the origin."
  @spec rotate(number()) :: t() | error
  def rotate(angle) when is_number(angle), do: rotate(new(), angle)
  def rotate(_angle), do: Check.bad(:number)

  @doc "The transform followed by a rotation by `angle` degrees about the origin."
  @spec rotate(t(), number()) :: t() | error
  def rotate(%__MODULE__{} = t, angle) when is_number(angle), do: push(t, {:rotate, angle})
  def rotate(t, angle), do: Check.types([{t, @transform}, {angle, :number}])

  @doc "The transform followed by a rotation by `angle` degrees about `(cx, cy)`."
  @spec rotate(t(), number(), number(), number()) :: t() | error
  def rotate(%__MODULE__{} = t, angle, cx, cy)
      when is_number(angle) and is_number(cx) and is_number(cy),
      do: push(t, {:rotate, angle, cx, cy})

  def rotate(t, angle, cx, cy),
    do: Check.types([{t, @transform}, {angle, :number}, {cx, :number}, {cy, :number}])

  @doc "A uniform scale by `s`."
  @spec scale(number()) :: t() | error
  def scale(s) when is_number(s), do: scale(new(), s, s)
  def scale(_s), do: Check.bad(:number)

  @doc """
  With two numbers, a scale by `sx` and `sy`; with a transform and a number, the transform
  followed by a uniform scale.
  """
  @spec scale(number() | t(), number()) :: t() | error
  def scale(sx, sy) when is_number(sx) and is_number(sy), do: scale(new(), sx, sy)
  def scale(%__MODULE__{} = t, s) when is_number(s), do: scale(t, s, s)

  def scale(first, s) do
    first_faults =
      if is_number(first) or is_struct(first, __MODULE__), do: [], else: [{[], {:type, :number}}]

    {:error, first_faults ++ if(is_number(s), do: [], else: [{[1], {:type, :number}}])}
  end

  @doc "The transform followed by a scale by `sx` and `sy`."
  @spec scale(t(), number(), number()) :: t() | error
  def scale(%__MODULE__{} = t, sx, sy) when is_number(sx) and is_number(sy),
    do: push(t, {:scale, sx, sy})

  def scale(t, sx, sy), do: Check.types([{t, @transform}, {sx, :number}, {sy, :number}])

  @doc "The transform followed by a skew along x by `angle` degrees."
  @spec skew_x(t(), number()) :: t() | error
  def skew_x(%__MODULE__{} = t, angle) when is_number(angle), do: push(t, {:skew_x, angle})
  def skew_x(t, angle), do: Check.types([{t, @transform}, {angle, :number}])

  @doc "The transform followed by a skew along y by `angle` degrees."
  @spec skew_y(t(), number()) :: t() | error
  def skew_y(%__MODULE__{} = t, angle) when is_number(angle), do: push(t, {:skew_y, angle})
  def skew_y(t, angle), do: Check.types([{t, @transform}, {angle, :number}])

  @doc "The transform followed by the matrix `(a, b, c, d, e, f)`."
  @spec matrix(t(), number(), number(), number(), number(), number(), number()) :: t() | error
  def matrix(%__MODULE__{} = t, a, b, c, d, e, f)
      when is_number(a) and is_number(b) and is_number(c) and is_number(d) and is_number(e) and
             is_number(f),
      do: push(t, {:matrix, a, b, c, d, e, f})

  def matrix(t, a, b, c, d, e, f),
    do: Check.types([{t, @transform} | Enum.map([a, b, c, d, e, f], &{&1, :number})])

  @doc "Whether the transform has no operation."
  @spec empty?(t()) :: boolean() | error
  def empty?(%__MODULE__{operations: []}), do: true
  def empty?(%__MODULE__{}), do: false
  def empty?(_t), do: Check.bad(:transform)

  @doc "The operations of `first` then those of `second`."
  @spec concat(t(), t()) :: t() | error
  def concat(%__MODULE__{operations: a}, %__MODULE__{operations: b})
      when is_list(a) and is_list(b),
      do: %__MODULE__{operations: a ++ b}

  def concat(first, second), do: Check.types([{first, @transform}, {second, @transform}])

  @doc """
  The operations folded into one affine matrix, `M = Op₁ · Op₂ · … · Opₙ`, so the last
  operation applies to a point first, exactly as the `transform` attribute does;
  `rotate(a, cx, cy)` is `translate(cx, cy) rotate(a) translate(-cx, -cy)`.

      iex> Macaw.Draw.IR.Transform.translate(10, 20) |> Macaw.Draw.IR.Transform.to_matrix()
      {1.0, 0.0, 0.0, 1.0, 10.0, 20.0}
  """
  @spec to_matrix(t()) :: matrix() | error
  def to_matrix(%__MODULE__{operations: operations}) when is_list(operations) do
    case bad_operations(operations) do
      [] -> Enum.reduce(operations, {1.0, 0.0, 0.0, 1.0, 0.0, 0.0}, &multiply(&2, matrix_of(&1)))
      faults -> {:error, faults}
    end
  end

  def to_matrix(_t), do: Check.bad(:transform)

  @doc """
  The product `m1 · m2` of two affine matrices: applying it to a point applies `m2` and
  then `m1`.
  """
  @spec multiply(matrix(), matrix()) :: matrix() | error
  def multiply({a1, b1, c1, d1, e1, f1} = m1, {a2, b2, c2, d2, e2, f2} = m2) do
    if matrix?(m1) and matrix?(m2) do
      {
        a1 * a2 + c1 * b2,
        b1 * a2 + d1 * b2,
        a1 * c2 + c1 * d2,
        b1 * c2 + d1 * d2,
        a1 * e2 + c1 * f2 + e1,
        b1 * e2 + d1 * f2 + f1
      }
    else
      matrix_faults([m1, m2])
    end
  end

  def multiply(m1, m2), do: matrix_faults([m1, m2])

  @doc "An affine matrix applied to a point `{x, y}`."
  @spec apply_matrix(matrix(), {number(), number()}) :: {number(), number()} | error
  def apply_matrix({a, b, c, d, e, f} = m, {x, y}) when is_number(x) and is_number(y) do
    if matrix?(m), do: {a * x + c * y + e, b * x + d * y + f}, else: matrix_faults([m])
  end

  def apply_matrix(m, point) do
    m_faults = if matrix?(m), do: [], else: [{[], {:type, :matrix}}]
    {:error, m_faults ++ if(point?(point), do: [], else: [{[1], {:type, :point}}])}
  end

  @doc """
  The SVG `transform` attribute's text: the operations joined by spaces.

      iex> Macaw.Draw.IR.Transform.translate(22.5, 0) |> Macaw.Draw.IR.Transform.to_string()
      "translate(22.5,0)"
  """
  @spec to_string(t()) :: String.t() | error
  def to_string(%__MODULE__{operations: operations}) when is_list(operations) do
    case bad_operations(operations) do
      [] -> Enum.map_join(operations, " ", &written/1)
      faults -> {:error, faults}
    end
  end

  def to_string(_t), do: Check.bad(:transform)

  @doc false
  # The faults of a transform's operations, each `{[:operations, i], {:bad_transform, op}}`
  # (spec/10 §2.5).
  @spec bad_operations(list()) :: [Macaw.Layers.Fault.t()]
  def bad_operations(operations) do
    for {op, i} <- Enum.with_index(operations),
        not operation?(op),
        do: {[:operations, i], {:bad_transform, op}}
  end

  defp operation?({:translate, x, y}), do: is_number(x) and is_number(y)
  defp operation?({:rotate, a}), do: is_number(a)
  defp operation?({:rotate, a, cx, cy}), do: is_number(a) and is_number(cx) and is_number(cy)
  defp operation?({:scale, sx, sy}), do: is_number(sx) and is_number(sy)
  defp operation?({:skew_x, a}), do: is_number(a)
  defp operation?({:skew_y, a}), do: is_number(a)
  defp operation?({:matrix, _, _, _, _, _, _} = op), do: op |> Tuple.delete_at(0) |> matrix?()
  defp operation?(_op), do: false

  defp matrix_of({:translate, tx, ty}), do: {1.0, 0.0, 0.0, 1.0, tx * 1.0, ty * 1.0}
  defp matrix_of({:scale, sx, sy}), do: {sx * 1.0, 0.0, 0.0, sy * 1.0, 0.0, 0.0}

  defp matrix_of({:rotate, angle}) do
    rad = angle * :math.pi() / 180
    {cos, sin} = {:math.cos(rad), :math.sin(rad)}
    {cos, sin, -sin, cos, 0.0, 0.0}
  end

  defp matrix_of({:rotate, angle, cx, cy}) do
    matrix_of({:translate, cx, cy})
    |> multiply(matrix_of({:rotate, angle}))
    |> multiply(matrix_of({:translate, -cx, -cy}))
  end

  defp matrix_of({:skew_x, angle}),
    do: {1.0, 0.0, :math.tan(angle * :math.pi() / 180), 1.0, 0.0, 0.0}

  defp matrix_of({:skew_y, angle}),
    do: {1.0, :math.tan(angle * :math.pi() / 180), 0.0, 1.0, 0.0, 0.0}

  defp matrix_of({:matrix, a, b, c, d, e, f}),
    do: {a * 1.0, b * 1.0, c * 1.0, d * 1.0, e * 1.0, f * 1.0}

  defp written({:translate, x, y}), do: "translate(#{num(x)},#{num(y)})"
  defp written({:rotate, a}), do: "rotate(#{num(a)})"
  defp written({:rotate, a, cx, cy}), do: "rotate(#{num(a)},#{num(cx)},#{num(cy)})"
  defp written({:scale, sx, sy}) when sx == sy, do: "scale(#{num(sx)})"
  defp written({:scale, sx, sy}), do: "scale(#{num(sx)},#{num(sy)})"
  defp written({:skew_x, a}), do: "skewX(#{num(a)})"
  defp written({:skew_y, a}), do: "skewY(#{num(a)})"

  defp written({:matrix, a, b, c, d, e, f}),
    do: "matrix(#{Enum.map_join([a, b, c, d, e, f], ",", &num/1)})"

  defp num(n), do: Path.format_number(n)

  defp matrix?({a, b, c, d, e, f}),
    do: Enum.all?([a, b, c, d, e, f], &is_number/1)

  defp matrix?(_m), do: false

  defp point?({x, y}), do: is_number(x) and is_number(y)
  defp point?(_p), do: false

  defp matrix_faults(ms) do
    faults =
      for {m, i} <- Enum.with_index(ms),
          not matrix?(m),
          do: {if(i == 0, do: [], else: [i]), {:type, :matrix}}

    {:error, faults}
  end

  defp push(%__MODULE__{operations: ops} = t, op) when is_list(ops),
    do: %{t | operations: ops ++ [op]}

  defp push(t, op), do: %{t | operations: [op]}
end
