defmodule Mycelium.Service.Manage.Auth do
  @moduledoc false
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    cond do
      # The session endpoint authenticates by the body secret, not a header.
      conn.path_info == ["session"] and conn.method == "POST" ->
        conn

      true ->
        case bearer(conn) do
          {:ok, key} -> assign(conn, :api_key, key)
          :error -> conn |> put_resp_content_type("application/json") |> send_unauthorized()
        end
    end
  end

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> key] -> {:ok, key}
      _ -> :error
    end
  end

  defp send_unauthorized(conn) do
    conn
    |> send_resp(401, ~s({"error":{"message":"invalid credentials"}}))
    |> halt()
  end
end

defmodule Mycelium.Service.Manage do
  @moduledoc """
  The HTTP JSON adapter for the `mycelium.mycelium-manage` capability.

  Thin by contract: it forwards the bearer key and the request to
  `Mycelium.Manage.call/3` and maps results to status codes. It adds no
  authorization, scoping, or mutation logic of its own — anything it needs
  beyond forwarding is a missing operation in the manage capability.
  """

  use Plug.Router
  import Plug.Conn

  plug(:match)
  plug(Mycelium.Service.Manage.Auth)
  plug(Plug.Parsers,
    parsers: [:json],
    pass: ["application/json"],
    json_decoder: Jason
  )
  plug(:dispatch)

  post "/session" do
    # The session endpoint authenticates by the body secret, not the header.
    respond(
      Mycelium.Manage.call(nil, "session.resolve", %{"secret" => conn.body_params["secret"]}),
      conn
    )
  end

  get "/summary" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "summary.get", %{}), conn, [])
  end

  get "/agents" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "agents.list", %{}), conn)
  end

  post "/agents" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "agents.create", conn.body_params), conn,
      created: "agent")
  end

  post "/agents/:id/update" do
    params = Map.put(conn.body_params, "id", conn.path_params["id"])
    respond(Mycelium.Manage.call(conn.assigns.api_key, "agents.update", params), conn)
  end

  post "/agents/:id/delete" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "agents.delete", %{"id" => conn.path_params["id"]}),
      conn)
  end

  get "/users" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "users.list", %{}), conn)
  end

  post "/users" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "users.create", conn.body_params), conn,
      created: "user")
  end

  post "/users/:id/update" do
    params = Map.put(conn.body_params, "id", conn.path_params["id"])
    respond(Mycelium.Manage.call(conn.assigns.api_key, "users.update", params), conn)
  end

  post "/users/:id/delete" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "users.delete", %{"id" => conn.path_params["id"]}),
      conn)
  end

  get "/resources" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "resources.list", %{}), conn)
  end

  post "/resources" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "resources.create", conn.body_params), conn,
      created: "resource")
  end

  post "/resources/:id/update" do
    params = Map.put(conn.body_params, "id", conn.path_params["id"])
    respond(Mycelium.Manage.call(conn.assigns.api_key, "resources.update", params), conn)
  end

  post "/resources/:id/delete" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "resources.delete", %{"id" => conn.path_params["id"]}),
      conn)
  end

  get "/connections" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "connections.list", %{}), conn)
  end

  post "/connections" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "connections.create", conn.body_params), conn,
      created: "connection")
  end

  post "/connections/:id/state" do
    params = Map.put(conn.body_params, "id", conn.path_params["id"])
    respond(Mycelium.Manage.call(conn.assigns.api_key, "connections.state", params), conn)
  end

  post "/connections/:id/delete" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "connections.delete", %{"id" => conn.path_params["id"]}),
      conn)
  end

  get "/approvals" do
    respond(Mycelium.Manage.call(conn.assigns.api_key, "approvals.list", %{}), conn)
  end

  post "/approvals/:id/decide" do
    params = Map.put(conn.body_params, "id", conn.path_params["id"])
    respond(Mycelium.Manage.call(conn.assigns.api_key, "approvals.decide", params), conn)
  end

  match _ do
    if conn.halted do
      conn
    else
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(404, ~s({"error":{"message":"unknown route"}}))
    end
  end

  # -- result → HTTP mapping ---------------------------------------------------

  defp respond(result, conn, opts \\ [])

  defp respond({:ok, body}, conn, opts) do
    created_key = Keyword.get(opts, :created)

    status =
      cond do
        body["outcome"] == "queued" -> 202
        created_key && body[created_key] != nil -> 201
        true -> 200
      end

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end

  defp respond({:error, %{code: code, message: message}}, conn, _opts) do
    status =
      case code do
        :unauthorized -> 401
        :not_found -> 404
        :refused -> 422
        :invalid -> 400
      end

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{"error" => %{"message" => message}}))
  end
end
