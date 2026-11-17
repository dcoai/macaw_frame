defmodule Macaw.Frame.Hooks do
  @moduledoc """
  The Frame's client hooks (spec/10 §7, §7.11), copied from visualize's `Visualize.Hooks`
  (its file list, `ratio/1` and `resolution/1`; `install!/0` and `js_code/0` are not carried
  over: hooks are static files declared through the component contract, imported by the
  host's JS that `macaw_live` generates from the registry).

  `hooks/0` is the map the Frame declares in `hooks:` (macaw_component 01 §1.8), each hook
  a static ES module in `priv/static/macaw_frame/` whose default export is the hook
  object; `shared/0` the sibling modules they import; `files/0` both. Every hook imports
  only its siblings and `/macaw_component/client.js` (`bus`, `announce`, `emit`,
  `request`, `onAnswer`, `reportSize`), holds no `eval` or `new Function`, and styles its
  overlays by classes and the CSSOM, never a `style` attribute.

  **The pixel ratio** (§7.11, visualize #1023, #1025, D-266): `FrameResize` reports it with
  each size; `ratio/1` reads a reported value, a number in `[1, 4]` as it is, one outside
  clamped to it, anything else `1`, never an atom; `resolution/1` is a view's drawing
  resolution, the `ratio` a plain map holds, `1` where it holds none.
  """

  @hooks %{
    "FrameTooltip" => "priv/static/macaw_frame/tooltip.js",
    "FrameCrosshair" => "priv/static/macaw_frame/crosshair.js",
    "FrameBrush" => "priv/static/macaw_frame/brush.js",
    "FrameZoom" => "priv/static/macaw_frame/zoom.js",
    "FrameLegend" => "priv/static/macaw_frame/legend.js",
    "FrameKeyboard" => "priv/static/macaw_frame/keyboard.js",
    "FrameResize" => "priv/static/macaw_frame/resize.js",
    "FrameMotion" => "priv/static/macaw_frame/motion_hook.js",
    "FrameCanvas" => "priv/static/macaw_frame/canvas.js",
    "FrameBinary" => "priv/static/macaw_frame/binary.js",
    "FrameIncremental" => "priv/static/macaw_frame/incremental.js"
  }

  @shared ~w(decoder.js motion.js items.js sync.js)
          |> Enum.map(&("priv/static/macaw_frame/" <> &1))

  @ratio_min 1
  @ratio_max 4

  @doc "The Frame's hooks by name, each the package path of its static module."
  @spec hooks() :: %{String.t() => String.t()}
  def hooks, do: @hooks

  @doc "The sibling modules the hooks import."
  @spec shared() :: [String.t()]
  def shared, do: @shared

  @doc "Every client file of the Frame: the hooks' and their siblings'."
  @spec files() :: [String.t()]
  def files, do: Enum.sort(Map.values(@hooks) ++ @shared)

  @doc """
  A reported pixel ratio as the server reads it: a number in `[1, 4]` as it is, one
  outside clamped to it, anything else `1`.

      iex> Enum.map([2, 9, 0.5, "2", nil], &Macaw.Frame.Hooks.ratio/1)
      [2, 4, 1, 1, 1]
  """
  @spec ratio(term()) :: number()
  def ratio(ratio) when is_number(ratio), do: ratio |> max(@ratio_min) |> min(@ratio_max)
  def ratio(_other), do: @ratio_min

  @doc """
  A view's drawing resolution: the `ratio` a plain map holds, read by `ratio/1`, `1`
  where it holds none.

      iex> Macaw.Frame.Hooks.resolution(%{ratio: 2})
      2
      iex> Macaw.Frame.Hooks.resolution(%{})
      1
  """
  @spec resolution(term()) :: number()
  def resolution(held) when is_map(held) and not is_struct(held),
    do: ratio(Map.get(held, :ratio, Map.get(held, "ratio")))

  def resolution(_held), do: @ratio_min
end
