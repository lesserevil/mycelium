defmodule Mycelium.Core.Repo.Migrations.AddPortToConnections do
  use Ecto.Migration

  def change do
    alter table(:connections) do
      add :port, :integer
    end
  end
end
