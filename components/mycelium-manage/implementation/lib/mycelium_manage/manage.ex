defmodule Mycelium.Manage do
  @moduledoc """
  Mycelium's management API: the single documented operation set for
  user-facing application work.

  `call(api_key, operation, params)` resolves the key to the acting user,
  scopes every read and mutation to the actor's project, and applies the
  core domain's trust-ruled mutations. Transports — the service's HTTP
  adapter, the admin UI's LiveView socket — expose exactly these
  operations and nothing more.
  """

  import Ecto.Query
  alias Mycelium.Core
  alias Mycelium.Core.{Agent, Approval, Connection, Credential, Repo, Resource, User}

  @type error :: %{
          required(:code) => :unauthorized | :not_found | :refused | :invalid,
          required(:message) => String.t()
        }

  @ops ~w(session.resolve summary.get agents.list agents.create agents.update agents.delete
          users.list users.create users.update users.delete
          resources.list resources.create resources.update resources.delete
          connections.list connections.create connections.state connections.delete
          approvals.list approvals.decide)

  # -- session ---------------------------------------------------------------

  def call(_api_key, "session.resolve", %{"secret" => secret}) when is_binary(secret) do
    case resolve_api_key(secret) do
      {:ok, user} ->
        {:ok, %{"user" => %{"id" => user.id, "forge_login" => user.forge_login,
                            "project_id" => user.project_id}}}

      :error ->
        {:error, err(:unauthorized, "invalid credentials")}
    end
  end

  def call(_api_key, "session.resolve", _params),
    do: {:error, err(:invalid, "secret is required")}

  # -- everything else: authenticated by the key ------------------------------

  def call(api_key, operation, params) when operation in @ops and is_map(params) do
    with {:ok, user} <- actor(api_key) do
      dispatch(user, operation, params)
    end
  end

  def call(_api_key, operation, _params) when operation in @ops,
    do: {:error, err(:invalid, "params must be a map")}

  def call(_api_key, _operation, _params), do: {:error, err(:invalid, "unknown operation")}

  defp actor(api_key) when is_binary(api_key) do
    case resolve_api_key(api_key) do
      {:ok, user} -> {:ok, user}
      :error -> {:error, err(:unauthorized, "invalid credentials")}
    end
  end

  defp actor(_), do: {:error, err(:unauthorized, "invalid credentials")}

  # -- dispatch ---------------------------------------------------------------

  defp dispatch(user, "summary.get", _params), do: {:ok, summary(user)}

  defp dispatch(user, "agents.list", _params), do: {:ok, %{"agents" => list_agents(user)}}

  defp dispatch(user, "agents.create", params) do
    case Core.add_agent(user.project_id, user, %{"name" => params["name"]}) do
      {:ok, agent} ->
        {:ok, %{"agent" => %{"id" => agent.id, "name" => agent.name}, "outcome" => "created"}}

      {:error, changeset} ->
        {:error, refused(changeset)}
    end
  end

  defp dispatch(user, "users.list", _params), do: {:ok, %{"users" => list_users(user)}}

  defp dispatch(user, "users.create", params) do
    attrs = %{"forge_login" => params["forge_login"], "approved_by_user_id" => user.id}

    case Core.add_user(user.project_id, attrs) do
      {:ok, created} ->
        {:ok, %{"user" => %{"id" => created.id, "forge_login" => created.forge_login},
                "outcome" => "created"}}

      {:error, changeset} ->
        {:error, refused(changeset)}
    end
  end

  defp dispatch(user, "resources.list", _params), do: {:ok, %{"resources" => list_resources(user)}}

  defp dispatch(user, "resources.create", params) do
    with {:ok, agent} <- project_agent(user, params["agent_id"]) do
      attrs = %{"name" => params["name"], "kind" => params["kind"],
                "protocol" => params["protocol"], "image" => params["image"]}

      case Core.request_resource(user.project_id, agent, attrs) do
        {:ok, resource, :policy_auto} ->
          {:ok, %{"resource" => %{"id" => resource.id, "name" => resource.name},
                  "outcome" => "policy_auto"}}

        {:ok, approval, :queued} ->
          {:ok, %{"approval_id" => approval.id, "outcome" => "queued"}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "connections.list", _params),
    do: {:ok, %{"connections" => list_connections(user)}}

  defp dispatch(user, "connections.create", params) do
    with {:ok, source} <- project_agent(user, params["source_id"]),
         {:ok, destination} <- project_destination(user, params["destination"]),
         {:ok, port} <- connection_port(params["port"]) do
      case Core.connect(source, destination, params["protocol"], port) do
        {:ok, connection, :auto} ->
          {:ok, %{"connection" => %{"id" => connection.id, "state" => to_string(connection.state)},
                  "outcome" => "auto"}}

        {:ok, approval, :queued} ->
          {:ok, %{"approval_id" => approval.id, "outcome" => "queued"}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "connections.state", params) do
    with {:ok, connection} <- project_active_connection(user, params["id"]),
         {:ok, state} <- one_of(params["state"], ~w(revoked closed),
                                "state must be revoked or closed") do
      case Core.set_connection_state(connection, String.to_atom(state)) do
        {:ok, updated} ->
          {:ok, %{"connection" => %{"id" => updated.id, "state" => to_string(updated.state)}}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "approvals.list", _params), do: {:ok, %{"approvals" => list_approvals(user)}}

  defp dispatch(user, "approvals.decide", params) do
    with {:ok, approval} <- project_approval(user, params["id"]),
         {:ok, decision} <- one_of(params["decision"], ~w(approve deny),
                                   "decision must be approve or deny") do
      decision_atom = if decision == "approve", do: :approved, else: :denied

      case Core.decide_approval(approval, user, decision_atom) do
        {:ok, _effect} -> {:ok, %{"ok" => true}}
        {:error, changeset} -> {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "agents.update", params) do
    with {:ok, agent} <- project_agent(user, params["id"]) do
      case Core.rename_agent(agent, user, params["name"]) do
        {:ok, agent} ->
          {:ok, %{"agent" => %{"id" => agent.id, "name" => agent.name}, "outcome" => "updated"}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "agents.delete", params) do
    with {:ok, agent} <- project_agent(user, params["id"]) do
      case Core.delete_agent(agent, user) do
        {:ok, _agent} -> {:ok, %{"ok" => true}}
        {:error, changeset} -> {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "users.update", params) do
    with {:ok, target} <- project_user(user, params["id"]) do
      case Core.rename_user(target, user, params["forge_login"]) do
        {:ok, updated} ->
          {:ok, %{"user" => %{"id" => updated.id, "forge_login" => updated.forge_login},
                  "outcome" => "updated"}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "users.delete", params) do
    with {:ok, target} <- project_user(user, params["id"]) do
      case Core.delete_user(target, user) do
        {:ok, _user} -> {:ok, %{"ok" => true}}
        {:error, changeset} -> {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "resources.update", params) do
    with {:ok, resource} <- project_resource(user, params["id"]) do
      attrs = %{"name" => params["name"], "kind" => params["kind"], "protocol" => params["protocol"]}

      case Core.update_resource(resource, user, attrs) do
        {:ok, updated} ->
          {:ok, %{"resource" => %{"id" => updated.id, "name" => updated.name},
                  "outcome" => "updated"}}

        {:error, changeset} ->
          {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "resources.delete", params) do
    with {:ok, resource} <- project_resource(user, params["id"]) do
      case Core.delete_resource(resource, user) do
        {:ok, _resource} -> {:ok, %{"ok" => true}}
        {:error, changeset} -> {:error, refused(changeset)}
      end
    end
  end

  defp dispatch(user, "connections.delete", params) do
    with {:ok, connection} <- project_connection(user, params["id"]) do
      case Core.delete_connection(connection, user) do
        {:ok, _connection} -> {:ok, %{"ok" => true}}
        {:error, changeset} -> {:error, refused(changeset)}
      end
    end
  end

  # -- reads (project-scoped) -------------------------------------------------

  defp summary(user) do
    pid = user.project_id

    %{"counts" => %{
      "users" => count(from(u in User, where: u.project_id == ^pid)),
      "users_approved" => count(from(u in User, where: u.project_id == ^pid and u.approved)),
      "agents" => count(from(a in Agent, where: a.project_id == ^pid)),
      "resources" => count(from(r in Resource, where: r.project_id == ^pid)),
      "connections_active" =>
        count(from(c in Connection, where: c.project_id == ^pid and c.state == :active)),
      "approvals_pending" =>
        count(from(p in Approval, where: p.project_id == ^pid and p.status == :pending))
    }}
  end

  defp list_agents(user) do
    from(a in Agent, where: a.project_id == ^user.project_id, order_by: a.name)
    |> Repo.all()
    |> Enum.map(fn agent ->
      owner = Repo.get!(User, agent.owner_user_id)
      sandbox = Repo.get_by(Mycelium.Core.Sandbox, subject_type: :agent, subject_id: agent.id)

      %{"id" => agent.id, "name" => agent.name, "is_main" => agent.is_main,
        "owner" => owner.forge_login,
        "gateway_sandbox_name" => sandbox && sandbox.gateway_sandbox_name,
        "gateway_state" => sandbox && sandbox.gateway_state}
    end)
  end

  defp list_users(user) do
    from(u in User, where: u.project_id == ^user.project_id,
      order_by: [desc: u.approved, asc: u.inserted_at])
    |> Repo.all()
    |> Enum.map(fn user ->
      %{"id" => user.id, "forge_login" => user.forge_login, "approved" => user.approved,
        "inserted_at" => DateTime.to_iso8601(user.inserted_at)}
    end)
  end

  defp list_resources(user) do
    from(r in Resource, where: r.project_id == ^user.project_id, order_by: r.name)
    |> Repo.all()
    |> Enum.map(fn resource ->
      sandbox = Repo.get_by(Mycelium.Core.Sandbox, subject_type: :resource, subject_id: resource.id)

      %{"id" => resource.id, "name" => resource.name, "kind" => resource.kind,
        "protocol" => resource.protocol, "created_via" => to_string(resource.created_via),
        "gateway_sandbox_name" => sandbox && sandbox.gateway_sandbox_name}
    end)
  end

  defp list_connections(user) do
    from(c in Connection, where: c.project_id == ^user.project_id,
      order_by: [desc: c.inserted_at], preload: [:source_agent])
    |> Repo.all()
    |> Enum.map(fn connection ->
      %{"id" => connection.id, "source" => connection.source_agent.name,
        "destination_type" => to_string(connection.destination_type),
        "destination_id" => connection.destination_id, "protocol" => connection.protocol,
        "port" => connection.port,
        "state" => to_string(connection.state), "tailcat" => connection.tailcat}
    end)
  end

  defp list_approvals(user) do
    from(p in Approval, where: p.project_id == ^user.project_id,
      order_by: [desc: p.status == :pending, desc: p.inserted_at], preload: [:decided_by])
    |> Repo.all()
    |> Enum.map(fn approval ->
      %{"id" => approval.id, "kind" => to_string(approval.kind), "payload" => approval.payload,
        "status" => to_string(approval.status), "summary" => approval_summary(approval),
        "decided_by" => approval.decided_by && approval.decided_by.forge_login,
        "decided_at" => approval.decided_at && DateTime.to_iso8601(approval.decided_at),
        "inserted_at" => DateTime.to_iso8601(approval.inserted_at)}
    end)
  end

  defp approval_summary(%Approval{kind: :connect_agents, payload: %{"connection_id" => cid}}) do
    case Repo.get(Connection, cid) do
      %Connection{} = connection ->
        source = Repo.get!(Agent, connection.source_agent_id)
        "agent #{source.name} -> #{destination_label(connection)} (#{connection.protocol})"

      nil ->
        "connection ##{cid}"
    end
  end

  defp approval_summary(%Approval{kind: :add_resource, payload: %{"name" => name, "kind" => kind}}),
    do: "resource #{name} (#{kind})"

  defp approval_summary(%Approval{kind: kind}), do: to_string(kind)

  defp destination_label(%Connection{destination_type: :agent, destination_id: id}),
    do: "agent #{Repo.get!(Agent, id).name}"

  defp destination_label(%Connection{destination_type: :resource, destination_id: id}),
    do: "resource #{Repo.get!(Resource, id).name}"

  # -- scoping ----------------------------------------------------------------

  # Lookups happen only within the actor's project; a foreign project's
  # identifiers are simply unknown here.

  defp project_agent(user, id) when is_integer(id) do
    case Repo.one(from(a in Agent, where: a.id == ^id and a.project_id == ^user.project_id)) do
      %Agent{} = agent -> {:ok, agent}
      nil -> {:error, err(:not_found, "unknown agent")}
    end
  end
  defp project_agent(user, id) when is_binary(id), do: project_agent(user, int_id(id))

  defp project_agent(_user, _id), do: {:error, err(:not_found, "unknown agent")}

  defp project_destination(user, %{"type" => type, "id" => id}) when type in ["agent", "resource"] do
    int = int_id(id)

    record =
      case type do
        "agent" ->
          Repo.one(from(a in Agent, where: a.id == ^int and a.project_id == ^user.project_id))

        "resource" ->
          Repo.one(from(r in Resource, where: r.id == ^int and r.project_id == ^user.project_id))
      end

    case record do
      nil -> {:error, err(:not_found, "unknown destination")}
      record -> {:ok, record}
    end
  end

  defp project_destination(_user, _params),
    do: {:error, err(:invalid, "destination must be agent or resource")}

  defp project_active_connection(user, id) when is_integer(id) do
    case Repo.one(
           from(c in Connection,
             where: c.id == ^id and c.project_id == ^user.project_id and c.state == :active
           )
         ) do
      %Connection{} = connection -> {:ok, connection}
      nil -> {:error, err(:not_found, "unknown connection")}
    end
  end
  defp project_active_connection(user, id) when is_binary(id), do: project_active_connection(user, int_id(id))

  defp project_active_connection(_user, _id), do: {:error, err(:not_found, "unknown connection")}

  defp project_user(user, id) when is_integer(id) do
    case Repo.one(from(u in User, where: u.id == ^id and u.project_id == ^user.project_id)) do
      %User{} = user -> {:ok, user}
      nil -> {:error, err(:not_found, "unknown user")}
    end
  end
  defp project_user(user, id) when is_binary(id), do: project_user(user, int_id(id))

  defp project_user(_user, _id), do: {:error, err(:not_found, "unknown user")}

  defp project_resource(user, id) when is_integer(id) do
    case Repo.one(from(r in Resource, where: r.id == ^id and r.project_id == ^user.project_id)) do
      %Resource{} = resource -> {:ok, resource}
      nil -> {:error, err(:not_found, "unknown resource")}
    end
  end
  defp project_resource(user, id) when is_binary(id), do: project_resource(user, int_id(id))

  defp project_resource(_user, _id), do: {:error, err(:not_found, "unknown resource")}

  defp project_connection(user, id) when is_integer(id) do
    case Repo.one(from(c in Connection, where: c.id == ^id and c.project_id == ^user.project_id)) do
      %Connection{} = connection -> {:ok, connection}
      nil -> {:error, err(:not_found, "unknown connection")}
    end
  end
  defp project_connection(user, id) when is_binary(id), do: project_connection(user, int_id(id))

  defp project_connection(_user, _id), do: {:error, err(:not_found, "unknown connection")}

  defp project_approval(user, id) when is_integer(id) do
    case Repo.one(from(p in Approval, where: p.id == ^id and p.project_id == ^user.project_id)) do
      %Approval{} = approval -> {:ok, approval}
      nil -> {:error, err(:not_found, "unknown approval")}
    end
  end
  defp project_approval(user, id) when is_binary(id), do: project_approval(user, int_id(id))

  defp project_approval(_user, _id), do: {:error, err(:not_found, "unknown approval")}

  # A connection's destination service port is optional; when present it must
  # be a valid TCP port. Accepts integers and decimal strings.
  defp connection_port(nil), do: {:ok, nil}

  defp connection_port(port) do
    case Integer.parse(to_string(port)) do
      {int, ""} when int in 1..65_535 -> {:ok, int}
      _ -> {:error, err(:invalid, "port must be an integer between 1 and 65535")}
    end
  end

  # -- authentication ---------------------------------------------------------

  defp resolve_api_key(secret) when is_binary(secret) do
    candidates =
      Repo.all(from c in Credential, where: c.kind == :api_key, select: {c.material, c.user_id})

    with {:ok, user_id} <- find_material(candidates, secret),
         %User{approved: true} = user <- Repo.get(User, user_id) do
      {:ok, user}
    else
      _ -> :error
    end
  end

  defp resolve_api_key(_secret), do: :error

  defp find_material(candidates, secret) do
    case Enum.find(candidates, fn {material, _} ->
           Plug.Crypto.secure_compare(material || "", secret)
         end) do
      {_, user_id} -> {:ok, user_id}
      nil -> :error
    end
  end

  # -- small helpers ----------------------------------------------------------

  defp err(code, message), do: %{code: code, message: message}

  defp count(query), do: Repo.aggregate(query, :count, :id)

  defp int_id(id) do
    case Integer.parse(to_string(id)) do
      {int, ""} -> int
      _ -> nil
    end
  end

  defp one_of(value, allowed, message) do
    if is_binary(value) and value in allowed do
      {:ok, value}
    else
      {:error, err(:invalid, message)}
    end
  end

  defp refused(changeset) do
    message =
      case changeset.errors do
        [] ->
          "refused"

        errors ->
          errors
          |> Enum.map(fn {key, {msg, _}} -> "#{key} #{msg}" end)
          |> Enum.join("; ")
      end

    err(:refused, message)
  end
end
