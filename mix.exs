defmodule Pds.MixProject do
  use Mix.Project

  def project do
    [
      app: :pds,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    base = [extra_applications: [:logger]]

    # Don't auto-start in test mode - tests manage their own servers
    if Mix.env() == :test do
      base
    else
      Keyword.put(base, :mod, {Pds.Application, []})
    end
  end

  defp deps do
    [
      # HTTP (Bandit only)
      {:bandit, "~> 1.6"},
      {:plug, "~> 1.16"},
      {:req, "~> 0.5"},
      {:websock_adapter, "~> 0.5"},

      # Encoding
      {:cbor, "~> 1.0"},

      # Cryptography
      {:ex_secp256k1, "~> 0.7"},

      # Auth
      {:joken, "~> 2.6"},

      # Encoding utilities
      {:b58, "~> 1.0"}
    ]
  end
end
