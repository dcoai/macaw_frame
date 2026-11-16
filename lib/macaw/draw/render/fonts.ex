defmodule Macaw.Draw.Render.Fonts do
  @moduledoc """
  The raster target's font configuration and the bundled faces (spec/10 §9.6): **a
  raster never depends on the host's fonts**. New here: visualize's options of
  `Visualize.Render.to_png/2` (`:font_dirs`, `:system_fonts`, `:generic_families`), made
  one value whose default is the bundled faces with the system's fonts off.

  `%Macaw.Draw.Render.Fonts{dirs, system, families}`:

  | Field | Default | Meaning |
  |---|---|---|
  | `dirs` | `[bundled_dir()]` | font directories resvg loads, each existing, expanded, passed once |
  | `system` | `false` | whether the system's fonts are loaded too |
  | `families` | every CSS generic → `"DejaVu Sans"` | the family each of `serif`, `sans_serif`, `monospace`, `cursive` and `fantasy` names |

  The bundled faces are `priv/fonts/DejaVuSans.ttf` and `DejaVuSans-Bold.ttf`, DejaVu Sans
  regular and bold, under the Bitstream Vera license with DejaVu's changes in the public
  domain (`priv/fonts/LICENSE`); no serif, monospace or italic face is bundled, so every
  generic maps to DejaVu Sans until a design asks for another. A host adds directories and
  maps generics to families it ships with `new/1`, or turns the system on. Nothing is
  cached: resvg builds its font database per call from the flags, so a font added to a
  directory is seen by the next render.

      iex> fonts = Macaw.Draw.Render.Fonts.default()
      iex> {fonts.system, fonts.families[:sans_serif], fonts.dirs == [Macaw.Draw.Render.Fonts.bundled_dir()]}
      {false, "DejaVu Sans", true}
  """

  alias Macaw.Draw.Scale.Check

  @generics [:serif, :sans_serif, :monospace, :cursive, :fantasy]
  @bundled_family "DejaVu Sans"

  # The flag that names each generic's family.
  @flags %{
    serif: "--serif-family",
    sans_serif: "--sans-serif-family",
    monospace: "--monospace-family",
    cursive: "--cursive-family",
    fantasy: "--fantasy-family"
  }

  defstruct dirs: [], system: false, families: %{}

  @type generic :: :serif | :sans_serif | :monospace | :cursive | :fantasy
  @type t :: %__MODULE__{
          dirs: [String.t()],
          system: boolean(),
          families: %{generic() => String.t()}
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "The directory of the bundled faces, `priv/fonts` of the package."
  @spec bundled_dir() :: String.t()
  def bundled_dir do
    case :code.priv_dir(:macaw_frame) do
      dir when is_list(dir) -> dir |> List.to_string() |> Path.join("fonts")
      {:error, _} -> Path.expand("../../../../priv/fonts", __DIR__)
    end
  end

  @doc "The default configuration: the bundled faces alone, every generic DejaVu Sans."
  @spec default() :: t()
  def default,
    do: %__MODULE__{
      dirs: [bundled_dir()],
      system: false,
      families: Map.new(@generics, &{&1, @bundled_family})
    }

  @doc """
  A configuration over the default: `:dirs`, directories added after the bundled one;
  `:families`, a keyword list or map of generics to the families they name; `:system`,
  whether the system's fonts load too; `bundled: false` leaves the bundled directory out.
  A value of the wrong type is a fault at its key; a directory's existence is checked
  where it is used, by the raster, when the render runs.

      iex> {:ok, fonts} = Macaw.Draw.Render.Fonts.new(dirs: ["/srv/fonts"], families: [sans_serif: "Inter"])
      iex> {fonts.families.sans_serif, fonts.families.serif, List.last(fonts.dirs)}
      {"Inter", "DejaVu Sans", "/srv/fonts"}
  """
  @spec new(keyword()) :: {:ok, t()} | error
  def new(opts \\ [])

  def new(opts) when is_list(opts) do
    dirs = Keyword.get(opts, :dirs, [])
    families = Keyword.get(opts, :families, [])
    system = Keyword.get(opts, :system, false)
    bundled = Keyword.get(opts, :bundled, true)

    faults =
      for {key, _} = item <- opts,
          key not in [:dirs, :families, :system, :bundled],
          do: {[key], {:unknown, :option, inspect(elem(item, 0))}}

    faults =
      faults ++
        dir_faults(dirs) ++
        family_faults(families) ++
        if(is_boolean(system), do: [], else: [{[:system], {:type, :boolean}}]) ++
        if(is_boolean(bundled), do: [], else: [{[:bundled], {:type, :boolean}}])

    case faults do
      [] ->
        base = default()
        dirs = if(bundled, do: base.dirs, else: []) ++ Enum.map(dirs, &Path.expand/1)
        families = Map.merge(base.families, Map.new(families))
        {:ok, %__MODULE__{dirs: Enum.uniq(dirs), system: system, families: families}}

      faults ->
        {:error, faults}
    end
  end

  def new(_opts), do: Check.bad(:list)

  defp dir_faults(dirs) when is_list(dirs) do
    for {dir, i} <- Enum.with_index(dirs), not is_binary(dir), do: {[:dirs, i], {:type, :string}}
  end

  defp dir_faults(_dirs), do: [{[:dirs], {:type, :list}}]

  defp family_faults(families) when is_list(families) or is_map(families) do
    for item <- families, fault = family_fault(item), do: fault
  end

  defp family_faults(_families), do: [{[:families], {:type, :list}}]

  defp family_fault({generic, family}) when generic in @generics and is_binary(family), do: nil

  defp family_fault({generic, _family}) when generic in @generics,
    do: {[:families, generic], {:type, :string}}

  defp family_fault({generic, _family}), do: {[:families], {:unknown, :generic, inspect(generic)}}
  defp family_fault(_item), do: {[:families], {:type, :list}}

  @doc """
  The faults of a configuration a render would pass resvg: a directory that does not
  exist, a family that is not a string, a field of the wrong type; `[]` for one that can
  be used.
  """
  @spec faults(t()) :: [Macaw.Layers.Fault.t()]
  def faults(%__MODULE__{dirs: dirs, system: system, families: families})
      when is_list(dirs) and is_boolean(system) and is_map(families) do
    missing =
      for {dir, i} <- Enum.with_index(dirs),
          not (is_binary(dir) and File.dir?(dir)),
          do: {[:dirs, i], {:no_directory, dir}}

    missing ++ family_faults(families)
  end

  def faults(_fonts), do: [{[], {:type, :fonts}}]

  @doc """
  The resvg flags of a configuration: each directory as `--use-fonts-dir`, the system's
  fonts skipped unless on, each generic's family by its flag.

      iex> dir = Macaw.Draw.Render.Fonts.bundled_dir()
      iex> fonts = %Macaw.Draw.Render.Fonts{dirs: [dir], system: false, families: %{serif: "DejaVu Sans"}}
      iex> Macaw.Draw.Render.Fonts.flags(fonts) == ["--use-fonts-dir", dir, "--skip-system-fonts", "--serif-family", "DejaVu Sans"]
      true
  """
  @spec flags(t()) :: [String.t()] | error
  def flags(%__MODULE__{dirs: dirs, system: system, families: families} = fonts) do
    case faults(fonts) do
      [] ->
        (Enum.flat_map(dirs, &["--use-fonts-dir", &1]) ++
           if(system, do: [], else: ["--skip-system-fonts"]) ++
           for(generic <- @generics, family = families[generic], do: [@flags[generic], family]))
        |> List.flatten()

      faults ->
        {:error, faults}
    end
  end

  def flags(_fonts), do: Check.bad(:fonts)
end
