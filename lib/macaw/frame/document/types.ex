defmodule Macaw.Frame.Document.Types do
  @moduledoc """
  The type check of a design's bindings against its slots' schemas (spec/02 §7.3).

  **A field read through a scale has the type its scale needs**: a `:time` scale needs
  `:time`, a numeric scale `:number`, a band or ordinal scale `:category` or `:text`; a
  position channel read with no scale between needs `:number`; a `:term` field, which a
  column of colors is (data holds no color type), satisfies no need. A field whose schema
  type does not satisfy its need is `{:invalid_for, type}` at the channel that reads it, `type` the field's schema type: the one fault name for a
  scale and a type that do not pair. A layer's position channels (`x`, `x0`, `x1`, `y`,
  `y0`, `y1`) read the frame's `x` and `y` scales, renamed by its `scales`.

  `check_types/2` is pure and total over any map: what it cannot read it does not judge.

      iex> schema = Macaw.Data.Schema.new!(%{"t" => %{type: :category}, "v" => %{type: :number}})
      iex> design = %{frames: %{"main" => %{kind: "cartesian", scales: %{"x" => %{kind: :linear}}}},
      ...>   layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]}
      iex> Macaw.Frame.Document.Types.check_types(design, %{"s" => schema})
      {:error, [{[:layers, 0, :channels, "x"], {:invalid_for, :category}}]}
  """

  alias Macaw.Data.Schema

  @numeric [:linear, :log, :power, :sqrt, :symlog, :radial, :quantize, :quantile] ++
             [:threshold, :sequential, :diverging]
  @families %{
    "x" => "x",
    "x0" => "x",
    "x1" => "x",
    "y" => "y",
    "y0" => "y",
    "y1" => "y"
  }

  @doc """
  `:ok`, or every channel whose field's schema type its scale cannot take, by path. A
  slot's schema is a `Macaw.Data.Schema` or a map of field to its type.
  """
  @spec check_types(term(), term()) :: :ok | {:error, [Macaw.Layers.Fault.t(), ...]}
  def check_types(design, schemas) when is_map(design) and is_map(schemas) do
    frames = map(Map.get(design, :frames))

    faults =
      for {%{} = layer, i} <- Enum.with_index(list(Map.get(design, :layers))),
          not is_struct(layer),
          slot <- [slot_of(Map.get(layer, :data))],
          is_binary(slot),
          {channel, field} <- map(Map.get(layer, :channels)),
          family = Map.get(@families, channel),
          family != nil,
          field = field_name(field),
          is_binary(field),
          type = field_type(Map.get(schemas, slot), field),
          type != nil,
          not satisfies?(type, need(scale_kind(layer, family, frames))),
          do: {[:layers, i, :channels, channel], {:invalid_for, type}}

    if faults == [], do: :ok, else: {:error, faults}
  end

  def check_types(_design, _schemas), do: {:error, [{[], {:type, :map}}]}

  # What a scale of a kind needs of a field's type; no scale needs a number.
  defp need(:time), do: [:time]
  defp need(kind) when kind in [:band, :ordinal], do: [:category, :text]
  defp need(kind) when kind in @numeric, do: [:number]
  defp need(nil), do: [:number]
  defp need(_other), do: :any

  defp satisfies?(_type, :any), do: true
  defp satisfies?(type, needs), do: type in needs

  defp scale_kind(layer, family, frames) do
    name =
      case Map.get(layer, :scales) do
        %{} = renames when not is_struct(renames) -> Map.get(renames, family, family)
        _none -> family
      end

    frame =
      case {Map.get(layer, :frame), frames} do
        {f, frames} when is_binary(f) -> Map.get(frames, f)
        {_none, frames} when map_size(frames) == 1 -> frames |> Map.values() |> hd()
        _other -> nil
      end

    case frame do
      %{scales: %{} = scales} -> scale_of(Map.get(scales, name), frames, 0)
      _none -> nil
    end
  end

  defp scale_of(%{kind: kind}, _frames, _depth), do: kind

  defp scale_of({:frame, owner, scale}, frames, depth) when depth < 16 do
    case Map.get(frames, owner) do
      %{scales: %{} = scales} -> scale_of(Map.get(scales, scale), frames, depth + 1)
      _none -> nil
    end
  end

  defp scale_of(_other, _frames, _depth), do: nil

  defp field_type(%Schema{} = schema, field) do
    case Schema.fetch(schema, field, :type) do
      {:ok, type} -> type
      _none -> nil
    end
  end

  defp field_type(%{} = types, field) when not is_struct(types), do: Map.get(types, field)
  defp field_type(_schema, _field), do: nil

  defp field_name({:field, f}), do: f
  defp field_name(f), do: f

  defp slot_of(slot) when is_binary(slot), do: slot
  defp slot_of(%{slot: slot}) when is_binary(slot), do: slot
  defp slot_of(_data), do: nil

  defp map(%{} = map) when not is_struct(map), do: map
  defp map(_other), do: %{}

  defp list(list) when is_list(list), do: list
  defp list(_other), do: []
end
