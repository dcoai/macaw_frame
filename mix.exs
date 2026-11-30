defmodule Macaw.Frame.MixProject do
  use Mix.Project

  @source_url "https://github.com/dcoai/macaw_frame"
  @version "0.1.0-dev"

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
  # macaw_component joins with the Frame (step 5, spec/00 §8); Macaw.Draw needs only
  # macaw_base, macaw_layers and macaw_data (spec/06 §1.1).
  #
  # The package split (dco-tek/macaw/macaw#478 step 3, #132): what every Macaw package
  # shares is macaw_base's, and macaw_layers, macaw_data and macaw_component take it from
  # there. All four by git, pinned by commit, until the family's coordinated release (#478
  # step 9); Hex ~> then. CI fetches them over HTTPS with the job's token (.gitlab-ci.yml's
  # `insteadOf`), which each one's job token allowlist names this project for. Each sibling
  # asks for the others at these same commits, so none needs an override.
  defp deps do
    [
      # Names, faults and their formatter, the canonical encoding and digest, schema
      # versions and the optional-callback check (macaw_base spec/01). Pinned to its main
      # at macaw_base#1's merge.
      {:macaw_base,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_base.git",
       ref: "3da126d35435f7a44625d5063780258964c8bec1"},
      # The text measurement seam (`Macaw.Layers.Text`, its `Text.Metrics` behaviour and
      # estimate, macaw_layers#59), `Color.interpolate/4` (#60) and the resolved measurer
      # (`Text.measurer/1`, #63), on macaw_base, its own reasons worded by
      # `Macaw.Layers.Words` (macaw_layers#69). Pinned to its main at #69's merge.
      {:macaw_layers,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_layers.git",
       ref: "4fe244fd89e825001786fc1ef31d84672c77156b"},
      # The packed-column reads (`Table.packed/2`, `window/4`, `fold_column/4`, `extent/2`,
      # `count_valid/2`, macaw_data spec/01 §1.1.6, macaw_data#317) Macaw.Draw draws from.
      # 0.20 holds no color (macaw_data#447, #123, #127); 0.20.1 formats a measure at its
      # cost before ucum (macaw_data#459, #131). Pinned to its main at macaw_data#467's
      # merge: on macaw_base, without macaw_layers.
      {:macaw_data,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_data.git",
       ref: "2d3b250a9a4e946c0142641310f0ea6871bc5395"},
      # The render context's colors (`Context.colors`, `Context.color/3`,
      # macaw_component#101, #102) the Frame and the Legend read value colors from, and the
      # kit's fixtures carrying them (#103) (#123, #127). Pinned to its main at
      # macaw_component#108's merge, which takes macaw_base, macaw_layers and macaw_data at
      # the commits above.
      {:macaw_component,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_component.git",
       ref: "5a42beaf9653dff2622ef8d680f91d2b4752181c"},
      {:stream_data, "~> 1.1", only: :test},
      # The component kit reads renders as HTML with it (macaw_component spec/04 §1).
      {:lazy_html, "~> 0.1", only: :test},
      # A time zone database for the display-zone tests (spec/06 §8.4); the library reads
      # whichever one the host configures and takes none itself.
      {:tz, "~> 0.28", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      # Spec, tests and code kept aligned (macaw spec/00 §4.1); dev/test only.
      {:surfex, "~> 0.13.0", only: [:dev, :test], runtime: false}
    ]
  end
end
