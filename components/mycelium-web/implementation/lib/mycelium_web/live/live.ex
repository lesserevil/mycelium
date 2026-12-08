defmodule Mycelium.Web.Live do
  @moduledoc """
  Base for the admin LiveViews: layout wiring plus the shared refresh plumbing.

  Each admin LiveView schedules `:refresh` on connect and reloads its assigns
  in `handle_info(:refresh, ...)`; no PubSub in 0.1 — an externally made change
  shows up within one interval.
  """

  @interval_ms 5_000

  defmacro __using__(_opts) do
    quote do
      use Phoenix.LiveView, layout: {Mycelium.Web.Layouts, :app}

      import Mycelium.Web.Live,
        only: [schedule_refresh: 1, changeset_message: 1, flash_message: 1, flash_tone: 1]
    end
  end

  @doc "Schedule the next refresh tick; only meaningful once connected."
  def schedule_refresh(socket) do
    if Phoenix.LiveView.connected?(socket) do
      Process.send_after(self(), :refresh, @interval_ms)
    end

    socket
  end

  @doc "First human-readable message from a refused changeset."
  def changeset_message(changeset) do
    case changeset.errors do
      [] ->
        "refused"

      errors ->
        errors
        |> Enum.map(fn {key, {message, _}} -> "#{key} #{message}" end)
        |> Enum.join("; ")
    end
  end

  @doc "The flash text for a page: error first, then info."
  def flash_message(flash), do: flash["error"] || flash["info"]

  @doc "The flash tone matching `flash_message/1`."
  def flash_tone(flash), do: if(flash["error"], do: "error", else: "info")
end
