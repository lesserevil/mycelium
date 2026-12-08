# Synthesized Mix authority (dev projection). The declarative intent lives
# in mix-project.json; core resolves as a retained provider root in the
# authorized lifecycle, and as a path dep here.
defmodule MyceliumManage.MixProject do
  use Mix.Project

  def project do
    [
      app: :mycelium_manage,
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
    [
      {:ecto_sql, "~> 3.11"},
      {:postgrex, "~> 0.17"},
      {:jason, "~> 1.4"},
      {:plug_crypto, "~> 2.0"},
      {:mycelium_core, path: "../../mycelium-core/implementation"}
    ]
  end
end
