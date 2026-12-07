# Bootstrap an admin login: find-or-create the project and user, then mint an
# api_key credential and print it. Run from the service implementation (it has
# the core domain as a path dep) WITHOUT starting the app, so it works while
# the service is already running:
#
#   cd components/mycelium-service/implementation
#   FORGE_LOGIN=alice mix run --no-start ../../../scripts/admin-key.exs
#
# Optional env: PROJECT (default "demo"). The first user of a project is
# self-approved; later users are approved by the project's first approved
# user, which matches the core trust rules.

# Boot the domain only: --no-start skipped the dependency apps the Repo needs.
{:ok, _} = Application.ensure_all_started(:ecto_sql)
Mycelium.Core.Repo.start_link()

Ecto.Migrator.run(
  Mycelium.Core.Repo,
  Application.app_dir(:mycelium_core, "priv/repo/migrations"),
  :up,
  all: true
)

import Ecto.Query
alias Mycelium.Core
alias Mycelium.Core.Repo

project_name = System.get_env("PROJECT") || "demo"
login = System.get_env("FORGE_LOGIN") || raise("FORGE_LOGIN env var is required")

project =
  case Repo.one(from p in Mycelium.Core.Project, where: p.name == ^project_name) do
    nil ->
      {:ok, p} =
        Core.create_project(%{
          "name" => project_name,
          "repo_url" => "https://github.com/lesserevil/mycelium",
          "default_branch" => "main"
        })

      p

    p ->
      p
  end

user =
  case Repo.one(
         from u in Mycelium.Core.User,
           where: u.forge_login == ^login and u.project_id == ^project.id
       ) do
    nil ->
      approver =
        Repo.one(
          from u in Mycelium.Core.User,
            where: u.project_id == ^project.id and u.approved,
            order_by: u.inserted_at,
            limit: 1
        )

      attrs =
        if approver,
          do: %{"forge_login" => login, "approved_by_user_id" => approver.id},
          else: %{"forge_login" => login}

      {:ok, u} = Core.add_user(project, attrs)
      u

    u ->
      u
  end

key = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
{:ok, _credential} = Core.add_credential(user, %{"kind" => :api_key, "material" => key})

IO.puts("Project: #{project.name}")
IO.puts("User:    #{user.forge_login} (approved: #{user.approved})")
IO.puts("API key: #{key}")
