defmodule Mycelium.Web.ErrorHTML do
  @moduledoc """
  Minimal error pages; the endpoint's render_errors config points here.
  """

  def render("403.html", _assigns) do
    "<h1>Access denied</h1><p>Reload the page and try again.</p>"
  end

  def render("404.html", _assigns) do
    "<h1>Not found</h1><p><a href='/'>Back to the dashboard</a></p>"
  end

  def render("500.html", _assigns) do
    "<h1>Something went wrong</h1><p><a href='/'>Back to the dashboard</a></p>"
  end

  # Unknown templates are a real error, not a page to fake.
  def render(template, _assigns) when is_binary(template) do
    raise ArgumentError, "no error page template for #{inspect(template)}"
  end
end
