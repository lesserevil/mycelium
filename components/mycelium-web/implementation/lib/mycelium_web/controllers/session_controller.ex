defmodule Mycelium.Web.SessionController do
  @moduledoc """
  The api_key login/logout controller.

  Failures are deliberately indistinguishable: a valid key of an unapproved
  user and an unknown secret both return the same generic 401 page.
  """

  use Phoenix.Controller,
    formats: [:html],
    layouts: [html: Mycelium.Web.Layouts]

  plug :put_view, html: Mycelium.Web.SessionHTML
  plug :put_root_layout, html: {Mycelium.Web.Layouts, :root}

  def new(conn, _params), do: render(conn, :login, error: nil)

  def create(conn, %{"secret" => secret}) do
    case Mycelium.Web.Auth.login(secret) do
      {:ok, user} ->
        conn
        |> put_session(:user_id, user["id"])
        |> put_session(:forge_login, user["forge_login"])
        |> put_session(:api_key, secret)
        |> Phoenix.Controller.redirect(to: "/")

      {:error, :invalid} ->
        conn
        |> put_status(:unauthorized)
        |> render(:login,
          error: "That key was not accepted. Check the key and whether the account is approved."
        )
    end
  end

  def delete(conn, _params) do
    conn
    |> clear_session()
    |> Phoenix.Controller.redirect(to: "/login")
  end
end
