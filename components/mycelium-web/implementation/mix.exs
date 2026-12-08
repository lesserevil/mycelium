# Synthesized Mix authority (dev projection). The declarative intent lives in
# mix-project.json; core resolves as a retained provider root in the
# authorized lifecycle, and as a path dep here.
defmodule MyceliumWeb.MixProject do
  use Mix.Project

  def project do
    [
      app: :mycelium_web,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp deps do
    base = [
      {:phoenix, "~> 1.7"},
      {:phoenix_live_view, "~> 1.0"},
      {:phoenix_html, "~> 4.0"},
      {:plug, "~> 1.16"},
      {:bandit, "~> 1.5"},
      {:jason, "~> 1.4"},
      # The management API is the UI's only path to application work.
      {:mycelium_manage, path: "../../mycelium-manage/implementation"}
    ]

    # LiveViewTest needs an HTML parser to render element queries.
    if Mix.env() == :test, do: [{:lazy_html, ">= 0.1.0", only: :test} | base], else: base
  end
end
