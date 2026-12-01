defmodule Macaw.Frame.Document.Words do
  @moduledoc """
  The closed vocabularies a reader of a frame document looks words up in (spec/02 §9.3,
  §11.1).

  `keys/0` is every key of the schema, the singular wrappers of a typed fragment (§16.1)
  and the composite's keys: the map form reads a key as an atom only when this table has
  it, and keeps any other as its string for the validator to name. `atoms/0` is every word
  a `$atom` may spell: the schema's enumerations, the fact keys, the data model's words,
  the units, the theme's slots, anchors and frame points. Nothing here is made from a
  document: a layer kind's, a model's, an operation's and a generator's names stay strings,
  and a category value is the library's atom only when one of these tables has it.

      iex> Macaw.Frame.Document.Words.keys()["frames"]
      :frames
      iex> Macaw.Frame.Document.Words.atoms()["cubic_in_out"]
      :cubic_in_out
      iex> Macaw.Frame.Document.Words.keys()["line"]
      nil
  """

  alias Macaw.Frame.Document.Schema
  alias Macaw.Base.Vocabulary
  alias Macaw.Layers.Theme

  @wrappers [:composite, :layer, :label, :axis, :scale, :style, :paint, :slot, :var, :theme] ++
              [:meta, :interaction, :defaults, :budget, :layout]
  @units [:px, :pt, :pc, :in, :cm, :mm, :em, :pct]
  @frame_points [:top_left, :top_right, :bottom_left, :bottom_right, :center]
  @anchors [:title, :subtitle, :caption]
  @slots [:axis, :grid, :text, :background, :surface, :font_family] ++ Theme.size_slots()

  @theme_keys Map.values(Macaw.Layers.Theme.Words.keys())
  # The own keys of macaw_frame's first-cut kinds (spec/02 §5.3; 04-layer-kinds §4): the
  # tiles kind's `tiles` node and the choose kind's `on`, `cases` and `else`. A package's
  # kinds give theirs to a reader as `vocabulary:`.
  @kind_keys [:tiles, :url, :attribution, :subdomains, :max_zoom, :on, :cases, :else]
  @key_names Enum.uniq(Schema.key_names() ++ @wrappers ++ @theme_keys ++ @kind_keys ++ [:uses])
  @atom_names Enum.uniq(
                Schema.enum_members() ++
                  Schema.scale_kinds() ++
                  Schema.field_types() ++
                  Macaw.Frame.Fact.keys() ++
                  Macaw.Data.Schema.words() ++
                  Macaw.Units.Quantity.all() ++
                  Macaw.Data.Schema.polarities() ++
                  @units ++
                  @frame_points ++
                  @anchors ++
                  @slots ++
                  Schema.kinds() ++
                  (Macaw.Layers.Theme.Words.atoms() |> Map.values()) ++
                  Macaw.Layers.Color.Typed.ops() ++
                  [
                    :auto,
                    :window,
                    :none,
                    :under,
                    :min,
                    :max,
                    :boundary,
                    :per_px,
                    :term,
                    :duration
                  ]
              )

  @keys Vocabulary.table(@key_names)
  @atoms Vocabulary.table(@atom_names)

  @doc "The keys a document's map form reads as atoms (§11.1)."
  @spec keys() :: Vocabulary.table()
  def keys, do: @keys

  @doc "The atoms a document's `$atom` may spell (§9.3)."
  @spec atoms() :: Vocabulary.table()
  def atoms, do: @atoms

  @doc "The length units a unit value `{n, unit}` names (§3.9)."
  @spec units() :: [atom(), ...]
  def units, do: @units

  @doc "The corners and center a `{:frame, c}` anchor names (§6.3)."
  @spec frame_points() :: [atom(), ...]
  def frame_points, do: @frame_points

  @doc "The text anchors of a label (§6.3): `:title`, `:subtitle`, `:caption`."
  @spec anchors() :: [atom(), ...]
  def anchors, do: @anchors

  @doc "The theme slots a `:size`, `:font` or `:slot` position may name (§1.4)."
  @spec slots() :: [atom(), ...]
  def slots, do: @slots

  @doc "The singular wrapper keys of a typed fragment (§16.1)."
  @spec wrappers() :: [atom(), ...]
  def wrappers, do: @wrappers

  @doc """
  The member of `table` a string spells, or the string itself, never a new atom; any other
  term as it is.

      iex> Macaw.Frame.Document.Words.word(Macaw.Frame.Document.Words.atoms(), "linear")
      :linear
      iex> Macaw.Frame.Document.Words.word(Macaw.Frame.Document.Words.atoms(), "candlestick")
      "candlestick"
  """
  @spec word(term(), term()) :: term()
  def word(table, string) when is_map(table) and is_binary(string),
    do: Vocabulary.read(table, string)

  def word(_table, other), do: other
end
