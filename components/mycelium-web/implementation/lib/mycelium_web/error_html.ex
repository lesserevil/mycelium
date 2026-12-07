defmodule Mycelium.Web.ErrorHTML do
  @moduledoc """
  Minimal error pages; the endpoint's render_errors config points here.

  Render errors bypass the root layout, so each page carries its own HTML
  shell and the stylesheet link.
  """

  @shell "<!DOCTYPE html><html><head><meta charset='utf-8'>" <>
           "<link rel='stylesheet' href='/assets/app.css'></head><body>"

  def render("403.html", _assigns) do
    @shell <>
      "<div class='page'><h1>Access denied</h1><p>Reload the page and try again.</p></div></body></html>"
  end

  def render("404.html", _assigns) do
    @shell <>
      "<div class='page'><h1>Not found</h1><p><a href='/'>Back to the dashboard</a></p></div></body></html>"
  end

  def render("500.html", _assigns) do
    @shell <>
      "<div class='page'><h1>Something went wrong</h1><p><a href='/'>Back to the dashboard</a></p></div></body></html>"
  end

  # Unknown templates are a real error, not a page to fake.
  def render(template, _assigns) when is_binary(template) do
    raise ArgumentError, "no error page template for #{inspect(template)}"
  end
end
