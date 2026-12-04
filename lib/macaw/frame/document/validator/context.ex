defmodule Macaw.Frame.Document.Validator.Context do
  @moduledoc false
  # What the validator knows at a node (spec/02 §10.1): the design's declarations a
  # reference resolves against, the reader's options, and the frame and layer the walk is
  # inside. Built once per design from its canonical value, then narrowed by `enter/3` at
  # each node.

  alias Macaw.Layers.Theme

  @type t :: map()

  @doc false
  # The context of a whole design, `opts` the reader's: `profile:` (`:roles`), `layers:`
  # and `models:` (a registry `%{name => module}` each, `nil` when the reader gives none:
  # names are then not looked up), `generators:`.
  @spec design(map(), keyword()) :: t()
  def design(design, opts) do
    frames = map(design, :frames)

    %{
      partial?: false,
      refs?: true,
      profile: Keyword.get(opts, :profile, :roles),
      layers: Keyword.get(opts, :layers),
      models: Keyword.get(opts, :models),
      generators: Keyword.get(opts, :generators),
      operations: Keyword.get(opts, :operations),
      step_context: Keyword.get(opts, :step_context, %{}),
      no_generators: false,
      slots: map(design, :slots),
      vars: map(design, :vars),
      styles: map(design, :styles),
      defs: map(design, :defs),
      frames: frames,
      theme: theme_of(design, opts),
      # Whether a typed color's name is judged (spec/02 §3.2): against the theme the
      # design draws in when compilation gives it (`theme:`), or the theme the design
      # itself carries, built-in or inline. A design that carries none draws in its host's
      # theme, which only compilation knows, so a well-formed name passes here.
      colors?: Keyword.has_key?(opts, :theme) or Map.get(design, :theme) != nil,
      frame: one_frame(frames),
      layer: nil,
      site: nil,
      design: design
    }
  end

  @doc false
  # The context of a fragment validated alone (§16.1): no key required, no name looked up.
  @spec open(keyword()) :: t()
  def open(opts) do
    %{design(%{}, opts) | partial?: true, refs?: false}
  end

  @doc false
  # The context inside a frame or a layer: the frame its scales resolve in, the layer
  # whose slot its fields are read from.
  @spec frame(t(), String.t() | nil, term()) :: t()
  def frame(ctx, name, node), do: %{ctx | frame: {name, node}}

  @doc false
  @spec layer(t(), map()) :: t()
  def layer(ctx, layer), do: %{ctx | layer: layer}

  @doc false
  # The frame a layer or a label is drawn in: its own `frame`, else the design's one.
  @spec frame_of(t(), map()) :: {String.t() | nil, term()}
  def frame_of(%{frames: frames} = ctx, node) do
    case Map.get(node, :frame) do
      name when is_binary(name) -> {name, Map.get(frames, name)}
      _none -> ctx.frame || {nil, nil}
    end
  end

  @doc false
  # The theme a design's names are checked against (§2.5): a built-in theme it names, else
  # the default theme's names.
  @spec theme(term()) :: Theme.t()
  def theme(name) when is_binary(name) do
    case Theme.builtin(name) do
      %Theme{} = theme -> theme
      _other -> Theme.default()
    end
  end

  def theme(_other), do: Theme.default()

  defp theme_of(design, opts) do
    case Keyword.get(opts, :theme) do
      %Theme{} = theme -> theme
      _none -> Macaw.Frame.Document.Validator.Palette.theme(Map.get(design, :theme))
    end
  end

  defp one_frame(frames) when map_size(frames) == 1, do: frames |> Enum.at(0)
  defp one_frame(_frames), do: nil

  defp map(design, key) do
    case Map.get(design, key) do
      map when is_map(map) and not is_struct(map) -> map
      _other -> %{}
    end
  end
end
