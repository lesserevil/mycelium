defmodule Mycelium.Web.Auth do
  @moduledoc """
  api_key login, session resolution, and the LiveView mount guard.

  Login exchanges an `api_key` credential's secret for the owning user.
  Unapproved users and unknown secrets are indistinguishable (`:invalid`).
  """

  import Ecto.Query
  alias Mycelium.Core.{Credential, Repo, User}

  @doc """
  Resolve an api_key secret to an approved user: `{:ok, user}` or
  `{:error, :invalid}`. Secrets are compared with `Plug.Crypto.secure_compare`.
  """
  @spec login(binary, module) :: {:ok, User.t()} | {:error, :invalid}
  def login(secret, repo) when is_binary(secret) do
    candidates =
      repo.all(
        from c in Credential,
          where: c.kind == :api_key,
          select: {c.material, c.user_id}
      )

    with {:ok, user_id} <- find_material(candidates, secret),
         %User{approved: true} = user <- repo.get(User, user_id) do
      {:ok, user}
    else
      _ -> {:error, :invalid}
    end
  end

  def login(_secret, _repo), do: {:error, :invalid}

  defp find_material(candidates, secret) do
    case Enum.find(candidates, fn {material, _} ->
           Plug.Crypto.secure_compare(material || "", secret)
         end) do
      {_, user_id} -> {:ok, user_id}
      nil -> {:error, :not_found}
    end
  end

  @doc """
  Resolve the session's user id to an existing approved user: `{:ok, user}`
  or `{:error, :unauthenticated}`.
  """
  @spec current_user(%{optional(binary) => term}, module) ::
          {:ok, User.t()} | {:error, :unauthenticated}
  def current_user(session, repo) when is_map(session) do
    case session do
      %{"user_id" => id} ->
        case repo.get(User, id) do
          %User{approved: true} = user -> {:ok, user}
          _ -> {:error, :unauthenticated}
        end

      _ ->
        {:error, :unauthenticated}
    end
  end

  @doc """
  The `on_mount` hook enforcing authentication for the admin live_session.
  """
  def on_mount(:ensure_user, _params, session, socket) do
    case current_user(session, Repo) do
      {:ok, user} ->
        {:cont, Phoenix.Component.assign(socket, :current_user, user)}

      {:error, :unauthenticated} ->
        {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end
end
