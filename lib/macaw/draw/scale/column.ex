defmodule Macaw.Draw.Scale.Column do
  @moduledoc false
  # A packed column mapped through a scale in one pass (spec/06 §3.3): what
  # `Macaw.Draw.Scale.apply_column/2` runs. The column is a buffer of macaw_data's encoding
  # table (macaw_data spec/01 §1.1.6): int64 or float64 slots, little-endian, with a
  # validity bitmap least-significant bit first, or a piece of one. The answer is a float64
  # pixel binary, one slot a slot, NaN where `apply/2` answers no number.
  #
  # Linear and time scales map at the bare arithmetic, the domain's ends reduced once a
  # column, so no term is built a row (a float is written straight into the binary); every
  # other scale maps each value through its own `apply/2`. A missing slot holds zeros in
  # its buffer, so the column is mapped whole and its missing slots written NaN after,
  # read from the bitmap a byte at a time.

  alias Macaw.Draw.Scale.{Check, Linear, Time}

  # A quiet NaN: what a pixel binary holds where a reading is unplaced. A float pattern
  # never matches it, so a reader's float clause skips it and its next clause sees it.
  @nan <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>

  @doc false
  @spec nan() :: binary()
  def nan, do: @nan

  @typedoc "A form of the encoding table this maps: int64 or float64 slots."
  @type form :: :int64 | :float64

  @doc false
  # The column's form, its slots and missing slots read from what was given: `{:ok, form,
  # data, validity, offset, count}`, `data` and `validity` the buffers as given and the
  # run the slots `offset` to `offset + count - 1`; `:error` for anything else.
  @spec read(term()) ::
          {:ok, form(), binary(), binary() | nil, non_neg_integer(), non_neg_integer()}
          | :error
  def read({form, data})
      when form in [:int64, :float64] and is_binary(data) and rem(byte_size(data), 8) == 0,
      do: read({{form, data, nil}, 0, div(byte_size(data), 8)})

  def read({form, data, validity})
      when form in [:int64, :float64] and is_binary(data) and rem(byte_size(data), 8) == 0,
      do: read({{form, data, validity}, 0, div(byte_size(data), 8)})

  def read({{form, data, validity}, offset, count})
      when form in [:int64, :float64] and is_binary(data) and
             (is_binary(validity) or is_nil(validity)) and is_integer(offset) and offset >= 0 and
             is_integer(count) and count >= 0 do
    cond do
      (offset + count) * 8 > byte_size(data) -> :error
      is_binary(validity) and byte_size(validity) * 8 < offset + count -> :error
      true -> {:ok, form, data, validity, offset, count}
    end
  end

  def read(_column), do: :error

  @doc false
  # The pixel binary of a column through a scale (`Macaw.Draw.Scale.apply_column/2`), or,
  # with `finite: true`, with every position at or past 1.0e300 in magnitude unplaced as
  # well (a layer's reading, spec/04 §1.3).
  @spec map(struct(), term(), keyword()) :: binary() | {:error, list()}
  def map(scale, column, opts \\ []) do
    case read(column) do
      {:ok, form, data, validity, offset, count} ->
        slots = binary_part(data, offset * 8, count * 8)
        mapped = mapped(scale, form, slots, Keyword.get(opts, :finite, false))
        missing(mapped, validity, offset, count)

      :error ->
        {:error, [{[1], {:type, :column}}]}
    end
  end

  # -- the passes --------------------------------------------------------------------------

  defp mapped(%Linear{domain: [d0, d1], range: [r0, r1], clamp?: clamp?}, form, slots, finite?)
       when is_number(d0) and is_number(d1) and is_number(r0) and is_number(r1) do
    cond do
      d0 == d1 -> constant(r0 + 0.5 * (r1 - r0), slots, finite?)
      clamp? -> clamped(form, slots, d0, d1 - d0, r0, r1 - r0, finite?)
      true -> linear(form, slots, d0, d1 - d0, r0, r1 - r0, finite?)
    end
  end

  defp mapped(%Time{range: [r0, r1], clamp?: clamp?} = scale, :int64, slots, finite?)
       when is_number(r0) and is_number(r1) do
    case Time.domain_us(scale) do
      {t0, t1} when t0 == t1 -> instants_constant(r0 + 0.5 * (r1 - r0), slots, finite?)
      {t0, t1} -> instants(slots, t0, t1 - t0, r0, r1 - r0, clamp?, finite?)
      nil -> nans(slots)
    end
  end

  # A float is no instant (spec/06 §8.2): a time scale places none.
  defp mapped(%Time{}, :float64, slots, _finite?), do: nans(slots)

  defp mapped(scale, form, slots, finite?), do: each(scale, form, slots, finite?, [])

  # Linear: `apply/2`'s arithmetic, the domain's and range's differences taken once (the
  # same doubles `apply/2` computes).
  defp linear(:int64, slots, d0, span, r0, width, false),
    do:
      for(<<v::signed-little-64 <- slots>>,
        into: <<>>,
        do: <<r0 + (v - d0) / span * width::float-little-64>>
      )

  defp linear(:float64, slots, d0, span, r0, width, false),
    do:
      for(<<v::float-little-64 <- slots>>,
        into: <<>>,
        do: <<r0 + (v - d0) / span * width::float-little-64>>
      )

  # The finite bound written inline, so a slot costs the loop's one step and no call.
  defp linear(:int64, slots, d0, span, r0, width, true) do
    for <<v::signed-little-64 <- slots>>, into: <<>> do
      x = r0 + (v - d0) / span * width
      if abs(x) < 1.0e300, do: <<x::float-little-64>>, else: @nan
    end
  end

  defp linear(:float64, slots, d0, span, r0, width, true) do
    for <<v::float-little-64 <- slots>>, into: <<>> do
      x = r0 + (v - d0) / span * width
      if abs(x) < 1.0e300, do: <<x::float-little-64>>, else: @nan
    end
  end

  defp clamped(:int64, slots, d0, span, r0, width, finite?),
    do:
      for(<<v::signed-little-64 <- slots>>,
        into: <<>>,
        do: written(r0 + Check.clamp((v - d0) / span, 0, 1) * width, finite?)
      )

  defp clamped(:float64, slots, d0, span, r0, width, finite?),
    do:
      for(<<v::float-little-64 <- slots>>,
        into: <<>>,
        do: written(r0 + Check.clamp((v - d0) / span, 0, 1) * width, finite?)
      )

  # Time: integer microseconds, `position/6`'s arithmetic, an instant past the years a
  # `DateTime` holds unplaced as `apply/2` leaves it.
  defp instants(slots, t0, span, r0, width, false, false) do
    {lo, hi} = Time.us_bounds()

    for <<us::signed-little-64 <- slots>>, into: <<>> do
      if us >= lo and us <= hi, do: <<r0 + (us - t0) / span * width::float-little-64>>, else: @nan
    end
  end

  defp instants(slots, t0, span, r0, width, false, true) do
    {lo, hi} = Time.us_bounds()

    for <<us::signed-little-64 <- slots>>, into: <<>> do
      x = r0 + (us - t0) / span * width

      if us >= lo and us <= hi and abs(x) < 1.0e300,
        do: <<x::float-little-64>>,
        else: @nan
    end
  end

  defp instants(slots, t0, span, r0, width, clamp?, finite?) do
    {lo, hi} = Time.us_bounds()

    for <<us::signed-little-64 <- slots>>, into: <<>> do
      cond do
        us < lo or us > hi -> @nan
        clamp? -> written(r0 + Check.clamp((us - t0) / span, 0, 1) * width, finite?)
        true -> written(r0 + (us - t0) / span * width, finite?)
      end
    end
  end

  defp instants_constant(position, slots, finite?) do
    {lo, hi} = Time.us_bounds()
    value = written(position, finite?)

    for <<us::signed-little-64 <- slots>>, into: <<>> do
      if us >= lo and us <= hi, do: value, else: @nan
    end
  end

  defp constant(position, slots, finite?),
    do: :binary.copy(written(position, finite?), div(byte_size(slots), 8))

  defp nans(slots), do: :binary.copy(@nan, div(byte_size(slots), 8))

  # Any other scale: its own `apply/2` of each value.
  defp each(_scale, _form, <<>>, _finite?, acc), do: IO.iodata_to_binary(:lists.reverse(acc))

  defp each(scale, :int64, <<v::signed-little-64, rest::binary>>, finite?, acc),
    do:
      each(scale, :int64, rest, finite?, [placed(scale.__struct__.apply(scale, v), finite?) | acc])

  defp each(scale, :float64, <<v::float-little-64, rest::binary>>, finite?, acc),
    do:
      each(scale, :float64, rest, finite?, [
        placed(scale.__struct__.apply(scale, v), finite?) | acc
      ])

  defp placed(n, finite?) when is_number(n), do: written(n, finite?)
  defp placed(_unplaced, _finite?), do: @nan

  defp written(n, true), do: finite(n)
  defp written(n, false), do: <<n::float-little-64>>

  defp finite(n) when abs(n) < 1.0e300, do: <<n::float-little-64>>
  defp finite(_n), do: @nan

  # -- missing slots -----------------------------------------------------------------------

  # The mapped binary with every slot the bitmap marks missing written NaN: the bitmap read
  # a byte at a time over the run, a full byte passed by, so a column with no gap is never
  # copied.
  defp missing(mapped, nil, _offset, _count), do: mapped

  defp missing(mapped, validity, offset, count) do
    case gaps(validity, offset, count) do
      [] -> mapped
      slots -> IO.iodata_to_binary(punched(mapped, slots, 0))
    end
  end

  # The run's missing slots, relative to the run, ascending.
  defp gaps(validity, offset, count) do
    first = div(offset, 8)
    last = div(offset + count + 7, 8)
    bytes = binary_part(validity, first, last - first)
    gaps(bytes, first * 8 - offset, count, [])
  end

  defp gaps(<<>>, _at, _count, acc), do: :lists.reverse(acc)

  defp gaps(<<255, rest::binary>>, at, count, acc) when at >= 0 and at + 8 <= count,
    do: gaps(rest, at + 8, count, acc)

  defp gaps(<<byte, rest::binary>>, at, count, acc) do
    acc =
      Enum.reduce(0..7, acc, fn bit, acc ->
        slot = at + bit

        if slot >= 0 and slot < count and Bitwise.band(byte, Bitwise.bsl(1, bit)) == 0,
          do: [slot | acc],
          else: acc
      end)

    gaps(rest, at + 8, count, acc)
  end

  defp punched(mapped, [], from),
    do: [binary_part(mapped, from * 8, byte_size(mapped) - from * 8)]

  defp punched(mapped, [slot | slots], from),
    do: [
      binary_part(mapped, from * 8, (slot - from) * 8),
      @nan | punched(mapped, slots, slot + 1)
    ]
end
