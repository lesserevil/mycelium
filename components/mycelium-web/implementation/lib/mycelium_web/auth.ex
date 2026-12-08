defmodule Mycelium.Web.Auth do
  @moduledoc """
  api_key login, session resolution, and the LiveView mount guard.

  Login resolves the secret **through the management API** (`session.resolve`)
  — the web component holds no domain access. The session carries the
  presented key, which every subsequent API call forwards; the manage
  capability re-authorizes each call, so the session is display state only.
  """

  alias Mycelium.Web.Api

  @doc """
  Resolve an api_key secret through the management API: `{:ok, user_map}`
  or `{:error, :invalid}`. Unapproved users and unknown secrets are
  indistinguishable.
  """
  @spec login(binary) :: {:ok, map} | {:error, :invalid}
  def login(secret) when is_binary(secret) do
    case Mycelium.Manage.call(nil, "session.resolve", %{"secret" => secret}) do
      {:ok, %{"user" => user}} ->
        {:ok, user}

      _ ->
        {:error, :invalid}
    end
  end

  def login(_secret), do: {:error, :invalid}

  @doc """
  Resolve the signed session to the acting user: `{:ok, user_map}` (with
  the forwarded `api_key`) or `{:error, :unauthenticated}`.
  """
  @spec current_user(map) :: {:ok, map} | {:error, :unauthenticated}
  def current_user(session) when is_map(session) do
    with %{"user_id" => id, "forge_login" => login, "api_key" => key}
         when is_integer(id) and is_binary(login) and is_binary(key) <- session do
      {:ok, %{"id" => id, "forge_login" => login, "api_key" => key}}
    else
      _ -> {:error, :unauthenticated}
    end
  end

  @doc """
  The `on_mount` hook enforcing authentication for the admin live_session.
  """
  def on_mount(:ensure_user, _params, session, socket) do
    case current_user(session) do
      {:ok, user} ->
        {:cont, Phoenix.Component.assign(socket, :current_user, user)}

      {:error, :unauthenticated} ->
        {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end
end
