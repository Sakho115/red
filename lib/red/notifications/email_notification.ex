defmodule Red.Notifications.EmailNotification do
  @moduledoc """
  Defines email templates for notifications.
  """
  import Swoosh.Email

  def delivery(user, subject, body) do
    new()
    |> to({user.username || user.email, user.email})
    |> from({"Project Red", "no-reply@red.dev"})
    |> subject(subject)
    |> html_body("<div><h1>Red Notification</h1><p>#{body}</p></div>")
    |> text_body("Red Notification: #{body}")
  end
end
