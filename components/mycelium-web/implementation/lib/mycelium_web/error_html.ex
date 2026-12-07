defmodule Mycelium.Web.ErrorHTML do
  @moduledoc """
  Minimal error pages; the endpoint's render_errors config points here.
  """

  def render("404.html", _assigns) do
    "<h1>Not found</h1><p><a href='/'>Back to the dashboard</a></p>"
  end

  def render("500.html", _assigns) do
    "<h1>Something went wrong</h1><p><a href='/'>Back to the dashboard</a></p>"
  end

  def render(template, _assigns) when is_binary(template) do
    "<h1>Something went wrong</h1>"
  end
end
