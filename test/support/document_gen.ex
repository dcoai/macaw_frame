defmodule Macaw.Frame.Test.DocumentGen do
  @moduledoc """
  Generated frame documents (spec/14 §9): the fixture designs with their names respelled
  as arbitrary strings, every fragment of every kind their decomposition gives, and the
  same mutated (unknown keys, wrong types, bad names, deep nesting) for the never-raise
  properties. The generators of visualize's `chart_gen.ex`, for the frame document's
  shape.
  """

  import StreamData

  alias Macaw.Frame.Document
  alias Macaw.Frame.Test.Designs

  @doc "A name: a non-empty string, sometimes one a key or a palette entry also spells."
  @spec name() :: StreamData.t(String.t())
  def name do
    one_of([
      string(:alphanumeric, min_length: 1, max_length: 8),
      member_of(~w(fill stroke main x y series axis label title $price))
    ])
  end

  @doc "A fixture design with its slots', styles' and frames' names respelled."
  @spec design() :: StreamData.t(map())
  def design do
    bind(member_of(Designs.all()), fn {_name, design} ->
      bind(tuple({name(), name()}), fn {style, frame} ->
        constant(respell(design, style, frame))
      end)
    end)
  end

  # A style declared under a fresh name, and the one frame renamed, its layers and labels
  # following: a design stays valid however its names are spelled.
  defp respell(design, style, frame) do
    design
    |> Map.update(:styles, %{style => %{opacity: 0.5}}, &Map.put(&1, style, %{opacity: 0.5}))
    |> Map.update!(:frames, fn frames ->
      case Map.to_list(frames) do
        [{_old, node}] -> %{frame => node}
        _several -> frames
      end
    end)
  end

  @doc "A fragment of some kind of spec/02 §16.1: a site of a generated design's decomposition."
  @spec fragment() :: StreamData.t(map())
  def fragment do
    bind(design(), fn design ->
      design |> Document.decompose() |> Enum.map(& &1.local) |> member_of()
    end)
  end

  @doc "A design mutated: an unknown key, a wrong type, a bad name or deep nesting somewhere."
  @spec mutated() :: StreamData.t(term())
  def mutated do
    bind(design(), fn design ->
      one_of([
        constant(design),
        map(name(), &Map.put(design, &1, 1)),
        map(term(), &put_in(design, [:frames], &1)),
        map(term(), &Map.put(design, :layers, [&1])),
        map(term(), &Map.put(design, :styles, %{"s" => &1})),
        map(term(), &Map.put(design, :labels, [%{anchor: &1, text: &1}])),
        map(term(), &Map.put(design, :vars, %{"v" => &1})),
        map(term(), &Map.put(design, :meta, %{name: &1})),
        constant(nest(design, 40)),
        term()
      ])
    end)
  end

  @doc """
  Whether every string in a term is valid UTF-8, the only text JSON can carry: the
  kernel's `Macaw.Layers.Form.to_json/3` is given no other.
  """
  @spec utf8?(term()) :: boolean()
  def utf8?(text) when is_binary(text), do: String.valid?(text)
  def utf8?(%_{} = struct), do: struct |> Map.from_struct() |> utf8?()
  def utf8?(list) when is_list(list), do: Enum.all?(list, &utf8?/1)
  def utf8?(map) when is_map(map), do: Enum.all?(map, fn {k, v} -> utf8?(k) and utf8?(v) end)
  def utf8?(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> utf8?()
  def utf8?(_other), do: true

  defp nest(value, 0), do: value
  defp nest(value, n), do: nest(%{layers: [value]}, n - 1)
end
