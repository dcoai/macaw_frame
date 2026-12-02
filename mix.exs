defmodule Macaw.Frame.MixProject do
  use Mix.Project

  @source_url "https://github.com/dcoai/macaw_frame"
  @version "0.1.0"

  def project do
    [
      app: :macaw_frame,
      version: @version,
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # A Hex package is built only from the clean, pushed release tag (dco-tek/macaw/macaw#190).
      aliases: ["hex.publish": ["cmd elixir ci/release_guard.exs #{@version}", "hex.publish"]],
      description:
        "Macaw's visual components: the Frame, Sparkline and Legend, and Macaw.Draw, " <>
          "the pure drawing library under them.",
      source_url: @source_url,
      package: package(),
      docs: [main: "readme", extras: ["README.md", "CHANGELOG.md"], source_ref: "v#{@version}"]
    ]
  end

  def application, do: [extra_applications: [:logger]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib priv spec mix.exs README.md LICENSE CHANGELOG.md .formatter.exs)
    ]
  end

  # Pure Elixir (spec/00 §1.1, spec/14 §6): no native dependency, optional ones included.
  # macaw_component joins with the Frame (step 5, spec/00 §8); the drawing library is
  # macaw_draw's, which needs only macaw_base, macaw_layers, macaw_units and macaw_format
  # (macaw_draw spec/00).
  #
  # The package split (dco-tek/macaw/macaw#478 steps 3–5 and 7, #132, #134, #139): what
  # every Macaw package shares is macaw_base's, and macaw_layers, macaw_units, macaw_format,
  # macaw_data, macaw_component and macaw_draw take it from there. All seven from Hex, since
  # the family's release (#478 step 9).
  defp deps do
    [
      # Names, faults and their formatter, the canonical encoding and digest, schema
      # versions and the optional-callback check (macaw_base spec/01).
      {:macaw_base, "~> 0.1.1"},
      # The text measurement seam (`Macaw.Layers.Text`, its `Text.Metrics` behaviour and
      # estimate, macaw_layers#59), `Color.interpolate/4` (#60) and the resolved measurer
      # (`Text.measurer/1`, #63), on macaw_base, its own reasons worded by
      # `Macaw.Layers.Words` (macaw_layers#69).
      {:macaw_layers, "~> 0.6.0"},
      # Units as meaning (`Macaw.Units.Unit`, `Macaw.Units.Currency`, `Macaw.Units.Quantity`,
      # macaw_units spec/01): the codes, conversions, symbols and quantities an axis is drawn
      # in (dco-tek/macaw/macaw#478 step 4, #134).
      {:macaw_units, "~> 0.1.0"},
      # Presentation (`Macaw.Format` with its `Locale`, `Time` and `Measure`,
      # `Macaw.Format.Quantity`): every number and time a tick, a label or a tooltip writes,
      # a quantity's families and its title word (dco-tek/macaw/macaw#478 step 5, #134).
      {:macaw_format, "~> 0.1.0"},
      # The drawing library, `Macaw.Draw.*` (macaw_draw spec/00): scales, shapes, layouts,
      # geo, the scene and its renderers, every module name as it was in this package
      # (dco-tek/macaw/macaw#478 step 7, #139).
      {:macaw_draw, "~> 0.1.0"},
      # The packed-column reads (`Table.packed/2`, `window/4`, `fold_column/4`, `extent/2`,
      # `count_valid/2`, macaw_data spec/01 §1.1.6, macaw_data#317) the Frame draws from.
      # 0.20 holds no color (macaw_data#447, #123, #127); 0.20.1 formats a measure at its
      # cost before ucum (macaw_data#459, #131); 0.21 is on macaw_base and macaw_units,
      # without macaw_layers or macaw_format (macaw_data#469).
      {:macaw_data, "~> 0.21.1"},
      # The render context's colors (`Context.colors`, `Context.color/3`,
      # macaw_component#101, #102) the Frame and the Legend read value colors from, and the
      # kit's fixtures carrying them (#103) (#123, #127).
      {:macaw_component, "~> 0.13.0"},
      {:stream_data, "~> 1.1", only: :test},
      # The component kit reads renders as HTML with it (macaw_component spec/04 §1).
      {:lazy_html, "~> 0.1", only: :test},
      # A time zone database for the tests that draw a time axis in a display zone (macaw_draw
      # spec/06 §8.4); the library reads whichever one the host configures and takes none.
      {:tz, "~> 0.28", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      # Spec, tests and code kept aligned (macaw spec/00 §4.1); dev/test only.
      {:surfex, "~> 0.13.0", only: [:dev, :test], runtime: false}
    ]
  end
end
