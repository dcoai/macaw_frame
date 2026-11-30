defmodule Macaw.Frame.Parity.MixProject do
  # The parity gate (macaw_frame spec/12 §7): the same scenes drawn through macaw_frame
  # and through visualize, counted the same way on both sides. A project of its own beside
  # the package, so macaw_frame never depends on visualize: macaw_frame by path, visualize
  # at a pinned commit, both `only: :test`. CI runs it as the `verify:parity` job.
  #
  # Moving the pin is a change to this file and the lock, with both sides' counts in the
  # commit message (spec/12 §7), never a silent update.
  use Mix.Project

  # visualize's main on 2026-11-17.
  @visualize "0d8576b288c0570a28865867e38cf2e6b35eb17d"

  def project do
    [
      app: :macaw_frame_parity,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      # test/support holds the pairs, required by test/test_helper.exs, not tests.
      test_ignore_filters: [&String.starts_with?(&1, "test/support/")],
      deps: deps()
    ]
  end

  def application, do: [extra_applications: [:logger]]

  # Nothing is compiled ahead of the tests: test/test_helper.exs requires macaw_frame's
  # own Work, Grid, FrameLoop and PNG from the package's test support (read, not copied),
  # then the scenes of test/support, which draw with them.
  defp elixirc_paths(_env), do: []

  defp deps do
    [
      {:macaw_frame, path: "..", only: :test},
      {:visualize,
       git: "git@gitlab.conet.yarina.org:dco-tek/visualize.git", ref: @visualize, only: :test},
      # visualize asks for macaw_data ~> 0.16.0 and macaw_frame for the release with the
      # packed-column API (../mix.exs): one copy is loaded, macaw_frame's, and visualize is
      # compiled against it.
      # macaw_frame's own pin, its main at macaw_data#447's merge, which holds no color
      # (#127), until the release carrying it.
      {:macaw_data,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_data.git",
       ref: "7cc7d6aa3b959b40b44e0a071f3bb743c8ee2a85",
       override: true,
       only: :test},
      # visualize asks for Hex macaw_layers and macaw_frame for its main by git (the text
      # measurement seam, Color.interpolate/4 and the resolved measurer, ../mix.exs,
      # macaw_layers#59, #60 and #63): one copy is loaded, macaw_frame's at the same
      # commit. Hex ~> once macaw_layers releases.
      {:macaw_layers,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_layers.git",
       ref: "93a732ef558d4d197733dfee53fb7a0ee5b4b8e9",
       override: true,
       only: :test},
      # visualize's LiveView component (its grid's `drawn/4` and diff) compiles only with
      # LiveView loaded; the diffs of both sides are LiveView's (spec/12 §5.1).
      {:phoenix_live_view, "~> 1.0", only: :test},
      {:jason, "~> 1.4", only: :test},
      {:tz, "~> 0.28", only: :test}
    ]
  end
end
