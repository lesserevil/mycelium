defmodule Mycelium.Web.SessionHTML do
  @moduledoc "The login page."

  use Phoenix.Component

  def login(assigns) do
    ~H"""
    <div class="login-wrap">
      <div class="card">
        <div class="brand-line">Mycelium</div>
        <div :if={@error} class="flash error">{@error}</div>
        <form method="post" action="/login">
          <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
          <label for="secret">API key</label>
          <input type="password" id="secret" name="secret" required />
          <button type="submit">Log in</button>
        </form>
      </div>
    </div>
    """
  end
end
