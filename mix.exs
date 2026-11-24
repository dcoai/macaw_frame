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
  # macaw_layers and macaw_data (spec/06 §1.1).
  defp deps do
    [
      # git until macaw_layers releases the text measurement seam (`Macaw.Layers.Text`, its
      # `Text.Metrics` behaviour and estimate, macaw_layers#59) and `Color.interpolate/4`
      # (#60), and the resolved measurer (`Text.measurer/1`, #63); Hex ~> then. Pinned to
      # its main by commit; CI fetches it over HTTPS with the job's token (.gitlab-ci.yml's
      # `insteadOf`), which macaw_layers' job token allowlist must name this project for.
      {
        :macaw_layers,
        # macaw_data and macaw_component ask for Hex macaw_layers ~> 0.5.0, which a git
        # dependency cannot satisfy; this one serves all three.
        git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_layers.git",
        ref: "93a732ef558d4d197733dfee53fb7a0ee5b4b8e9",
        override: true
      },
      # The packed-column reads (`Table.packed/2`, `window/4`, `fold_column/4`, `extent/2`,
      # `count_valid/2`, macaw_data spec/01 §1.1.6, macaw_data#317) Macaw.Draw draws from.
      {:macaw_data, "~> 0.19.0"},
      # git until macaw_component releases the `segments/1` callback (macaw_component#71,
      # spec/02 §7.6) and the order-independent binding check (#73); Hex ~> then. Pinned to
      # its main by commit, at macaw_component#98's merge, which asks for macaw_data
      # ~> 0.19.0 as this project does, so neither needs an override. CI fetches it like
      # macaw_layers, and macaw_component's job token allowlist names this project.
      {:macaw_component,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_component.git",
       ref: "f4956989205781b48bc2b311eba73c97d8dcbba0"},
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
