defmodule Macaw.Frame.Test.Generators do
  @moduledoc """
  StreamData generators shared by the suites (spec/14 §9): numbers in and out of a
  domain, domains and ranges, degenerate inputs, and any term at all for the totality
  properties. Later steps add scenes, paths, documents and deliveries.
  """

  use ExUnitProperties

  @doc "A finite float or integer of moderate size."
  def number do
    one_of([integer(-1_000_000..1_000_000), float(min: -1.0e6, max: 1.0e6)])
  end

  @doc "A two-element numeric domain, possibly reversed or collapsed."
  def domain do
    gen(all(a <- number(), b <- number()), do: [a, b])
  end

  @doc "A strictly positive two-element domain (log scales)."
  def positive_domain do
    gen(all(a <- float(min: 1.0e-6, max: 1.0e6), b <- float(min: 1.0e-6, max: 1.0e6)),
      do: [a, b]
    )
  end

  @doc "A pixel range."
  def range do
    gen(all(a <- integer(0..2000), b <- integer(0..2000)), do: [a, b])
  end

  @doc """
  Any term, for totality: scalars, strings, atoms, lists, maps and tuples, nested, with
  the odd values a careless caller passes (nil, empty containers, NaN-free floats).
  """
  def any do
    one_of([
      constant(nil),
      constant([]),
      constant(%{}),
      boolean(),
      atom(:alphanumeric),
      string(:printable, max_length: 8),
      number(),
      term()
    ])
  end
end
