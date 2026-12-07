defmodule Mycelium.Web.SessionHTML do
  @moduledoc "The login page."

  use Phoenix.Component

  def login(assigns) do
    ~H"""
    <h1>Mycelium</h1>
    <div :if={@error} class="flash">{@error}</div>
    <form method="post" action="/login">
      <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
      <label for="secret">API key</label>
      <input type="password" id="secret" name="secret" required />
      <button type="submit">Log in</button>
    </form>
    """
  end
end
