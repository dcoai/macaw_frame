defmodule Macaw.Frame.Drawn do
  @moduledoc """
  The Frame's own drawn state, and how a state other than `live` is drawn over or in
  place of the drawing (spec/01 §4.3). Copied from the drawing-over parts of visualize's
  `Visualize.Board.State` and `Visualize.Board.Draw` (a state painted over the last
  drawing, so a person still sees the last data with what is wrong with it); the states
  are `Macaw.Component.Drawn`'s eight, and visualize's `:over_budget` and its SVG panels
  are not carried over.

  | The Frame's own | When |
  |---|---|
  | `:invalid` | the value holds faults: a delivery its slot cannot read, a schema version it was not compiled for, a document fault, a bound value of the wrong type |
  | `:capped` | a layer drew fewer of its rows than it was handed, by its own point ceiling |
  | `:live` | otherwise |

  A layer's pixel reduction (a continuous kind's drawn reduction keeping each pixel
  column's extremes) is not capped: it draws the picture its rows make.

  **The state drawn** is the higher of the host's assignment and the Frame's own,
  `Macaw.Component.Drawn.pick/1`, so the host's `crashed` and `down` win over the Frame's
  `invalid`, which wins over `loading`, as the contract's precedence orders them. The
  host's states (`crashed`, `down`, `loading`, `no_data`, `stale`, the host's `capped`)
  stay the host's: the Frame reads no clock and no source to decide one.

  **Where its notice stands** (`place/2`): with a drawing held, before it as a banner;
  with none, in its place; `:live` draws none. The notice is the contract's static one,
  `Macaw.Component.Drawn.render/2`, in every mode, its words, glyph and role every
  component's; `notice/3` with `:phrasing` writes the same notice as a `<span>`, for the
  Sparkline's phrasing content (§6).
  """

  alias Macaw.Component.Drawn
  alias Macaw.Frame.Value

  @doc "The Frame's own state (§4.3): `:invalid` with faults, `:capped` with a capped layer, `:live`."
  @spec own(term()) :: :invalid | :capped | :live
  def own(%Value{faults: [_ | _]}), do: :invalid
  def own(%Value{drawing: %{capped: true}}), do: :capped
  def own(_value), do: :live

  @doc """
  The state a Frame draws (§4.3): the higher of the host's `assigned` state and the
  value's own; an assignment that is no drawn state is read as `:live`.
  """
  @spec state(term(), term()) :: Drawn.t()
  def state(assigned, value) do
    assigned = if assigned in Drawn.all(), do: assigned, else: :live
    Drawn.pick([assigned, own(value)])
  end

  @doc """
  Where a state's notice stands (§4.3): `:banner` before a held drawing, `:in_place` of
  none, `:none` for `:live`.
  """
  @spec place(Drawn.t(), boolean()) :: :banner | :in_place | :none
  def place(:live, _held?), do: :none
  def place(_state, true), do: :banner
  def place(_state, false), do: :in_place

  @doc """
  A state's notice as markup (§4.3): `:flow` is the contract's `<p>`
  (`Macaw.Component.Drawn.render/2`); `:phrasing` the same classes, `data-mw-drawn`,
  glyph and words in a `<span>`, so it stays phrasing content (§6). `:live` is empty.
  """
  @spec notice(Drawn.t(), Macaw.Component.Context.t() | nil, :flow | :phrasing) :: iodata()
  def notice(state, context, content \\ :flow)

  def notice(:live, _context, _content), do: []

  def notice(state, context, :flow) do
    {:safe, iodata} = Drawn.render(state, context)
    iodata
  end

  def notice(state, _context, :phrasing) do
    class = state |> Atom.to_string() |> String.replace("_", "-")
    {:safe, words} = Phoenix.HTML.html_escape(Drawn.words(state))

    [
      ~s(<span class="mw-drawn mw-drawn-#{class}" data-mw-drawn="#{state}">),
      ~s(<span class="mw-glyph mw-glyph-#{Drawn.glyph(state)} mw-role-#{Drawn.role(state)}" aria-hidden="true"></span> ),
      words,
      "</span>"
    ]
  end
end
