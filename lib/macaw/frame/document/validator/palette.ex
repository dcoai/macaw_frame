defmodule Macaw.Frame.Document.Validator.Palette do
  @moduledoc false
  # A theme given inline (spec/02 §2.5): its fields as `Macaw.Layers.Theme` builds them,
  # its contracts `{:contract, message}` at `[:theme, :ramps, name]`, `[:theme, :colors,
  # name]` or `[:theme, :styles, name]`, its untrusted strings `{:unsafe, kind}` at their
  # paths; each fault re-rooted under the design's `theme`. The palette names a style
  # references resolve against are the theme's (`Validator.Types`).

  alias Macaw.Layers.Theme

  @doc false
  @spec held(atom(), map(), list(), map()) :: [Macaw.Layers.Fault.t()]
  def held(:design, %{theme: %{} = node}, path, _ctx) when not is_struct(node) do
    case Theme.new(node) do
      {:ok, theme} -> Theme.unsafe(theme) |> under(path ++ [:theme])
      {:error, faults} -> under(faults, path ++ [:theme])
    end
  end

  def held(_kind, _map, _path, _ctx), do: []

  @doc false
  # The theme a design's names resolve against (§2.5): its inline theme when one builds,
  # else the built-in it names, else the default.
  @spec theme(term()) :: Theme.t()
  def theme(%{} = node) when not is_struct(node) do
    case Theme.new(node) do
      {:ok, theme} -> theme
      {:error, _faults} -> Theme.default()
    end
  end

  def theme(name), do: Macaw.Frame.Document.Validator.Context.theme(name)

  defp under(faults, path), do: for({at, reason} <- faults, do: {path ++ at, reason})
end
