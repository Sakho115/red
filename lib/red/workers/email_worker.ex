defmodule Red.Workers.EmailWorker do
  @moduledoc """
  Unified Oban worker for Project Red transactional emails (OTP, magic link,
  email verification, and user notification digests).

  All interpolated values are HTML-escaped before inclusion in HTML bodies.
  """
  use Oban.Worker, queue: :mailers, max_attempts: 3

  alias Phoenix.HTML
  alias Red.Accounts
  alias Red.Mailer
  alias Red.Notifications.EmailNotification
  alias Swoosh.Email

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"to" => to, "code" => code}}) do
    {from_name, from_email} = mail_sender()
    escaped_code = escape(code)

    Email.new()
    |> Email.to(to)
    |> Email.from({from_name, from_email})
    |> Email.subject("Your #{from_name} Verification Code")
    |> Email.html_body("""
      <div style="font-family: system-ui, -apple-system, sans-serif; max-width: 560px; margin: 0 auto; padding: 24px; border: 1px solid #e2e8f0; border-radius: 12px; color: #0f172a;">
        <h2 style="margin: 0 0 12px; font-size: 20px;">Welcome to #{escape(from_name)}</h2>
        <p style="color: #475569; margin: 0 0 16px;">Your one-time verification code is:</p>
        <div style="background-color: #f8fafc; border: 1px solid #e2e8f0; padding: 16px; border-radius: 8px; text-align: center; margin: 16px 0;">
          <strong style="font-size: 28px; color: #dc2626; letter-spacing: 6px;">#{escaped_code}</strong>
        </div>
        <p style="color: #64748b; font-size: 13px; margin: 16px 0 0;">This code expires in 5 minutes. If you did not request it, you can ignore this email.</p>
      </div>
    """)
    |> Email.text_body("Your #{from_name} verification code is: #{code} (expires in 5 minutes).")
    |> Mailer.deliver()

    :ok
  end

  def perform(%Oban.Job{args: %{"to" => to, "token" => token, "kind" => "verify_email"}}) do
    {from_name, from_email} = mail_sender()
    url = RedWeb.Endpoint.url() <> "/auth/verify-email/#{URI.encode_www_form(token)}"
    escaped_url = escape(url)

    Email.new()
    |> Email.to(to)
    |> Email.from({from_name, from_email})
    |> Email.subject("Verify your email on #{from_name}")
    |> Email.html_body("""
      <div style="font-family: system-ui, -apple-system, sans-serif; max-width: 560px; margin: 0 auto; padding: 24px; border: 1px solid #e2e8f0; border-radius: 12px; color: #0f172a;">
        <h2 style="margin: 0 0 12px; font-size: 20px;">Confirm your email address</h2>
        <p style="color: #475569;">Click below to verify your email address for your #{escape(from_name)} account.</p>
        <div style="text-align: center; margin: 24px 0;">
          <a href="#{escaped_url}" style="background-color: #dc2626; color: #ffffff; padding: 12px 24px; text-decoration: none; border-radius: 8px; font-weight: 600; display: inline-block;">Verify Email</a>
        </div>
        <p style="color: #64748b; font-size: 12px; word-break: break-all;">#{escaped_url}</p>
      </div>
    """)
    |> Email.text_body("Verify your email on #{from_name}: #{url}")
    |> Mailer.deliver()

    :ok
  end

  def perform(%Oban.Job{args: %{"to" => to, "token" => token, "kind" => "reset_password"}}) do
    {from_name, from_email} = mail_sender()
    url = RedWeb.Endpoint.url() <> "/reset-password/#{URI.encode_www_form(token)}"
    escaped_url = escape(url)

    Email.new()
    |> Email.to(to)
    |> Email.from({from_name, from_email})
    |> Email.subject("Reset your #{from_name} password")
    |> Email.html_body("""
      <div style="font-family: system-ui, -apple-system, sans-serif; max-width: 560px; margin: 0 auto; padding: 24px; border: 1px solid #e2e8f0; border-radius: 12px; color: #0f172a;">
        <h2 style="margin: 0 0 12px; font-size: 20px;">Password Reset Request</h2>
        <p style="color: #475569;">Use the single-use link below to choose a new password for your #{escape(from_name)} account:</p>
        <div style="text-align: center; margin: 24px 0;">
          <a href="#{escaped_url}" style="background-color: #dc2626; color: #ffffff; padding: 12px 24px; text-decoration: none; border-radius: 8px; font-weight: 600; display: inline-block;">Reset Password</a>
        </div>
        <p style="color: #64748b; font-size: 12px; word-break: break-all;">#{escaped_url}</p>
        <p style="color: #64748b; font-size: 13px; margin-top: 16px;">This link expires in 1 hour. If you did not request it, you can ignore this email.</p>
      </div>
    """)
    |> Email.text_body("Reset your #{from_name} password: #{url} (expires in 1 hour).")
    |> Mailer.deliver()

    :ok
  end

  def perform(%Oban.Job{args: %{"to" => to, "token" => token}}) do
    {from_name, from_email} = mail_sender()
    url = RedWeb.Endpoint.url() <> "/auth/magic/#{URI.encode_www_form(token)}"
    escaped_url = escape(url)

    Email.new()
    |> Email.to(to)
    |> Email.from({from_name, from_email})
    |> Email.subject("Sign in to #{from_name}")
    |> Email.html_body("""
      <div style="font-family: system-ui, -apple-system, sans-serif; max-width: 560px; margin: 0 auto; padding: 24px; border: 1px solid #e2e8f0; border-radius: 12px; color: #0f172a;">
        <h2 style="margin: 0 0 12px; font-size: 20px;">Sign in to #{escape(from_name)}</h2>
        <p style="color: #475569;">Click the button below to sign in to your account:</p>
        <div style="text-align: center; margin: 24px 0;">
          <a href="#{escaped_url}" style="background-color: #dc2626; color: #ffffff; padding: 12px 24px; text-decoration: none; border-radius: 8px; font-weight: 600; display: inline-block;">Sign in</a>
        </div>
        <p style="color: #64748b; font-size: 13px;">Or copy this link into your browser:</p>
        <p style="color: #64748b; font-size: 12px; word-break: break-all;">#{escaped_url}</p>
        <p style="color: #64748b; font-size: 13px; margin-top: 16px;">This link expires in 15 minutes.</p>
      </div>
    """)
    |> Email.text_body("Sign in to #{from_name}: #{url}")
    |> Mailer.deliver()

    :ok
  end

  def perform(%Oban.Job{args: %{"user_id" => user_id, "subject" => subject, "body" => body}}) do
    case Accounts.get(user_id) do
      {:ok, user} ->
        EmailNotification.delivery(user, subject, body)
        |> Mailer.deliver()

        :ok

      _ ->
        {:error, :user_not_found}
    end
  end

  defp mail_sender do
    cfg = Application.get_env(:red, :mail, [])

    {Keyword.get(cfg, :from_name, "Project Red"),
     Keyword.get(cfg, :from_email, "noreply@example.com")}
  end

  defp escape(value) do
    value
    |> to_string()
    |> HTML.html_escape()
    |> HTML.safe_to_string()
  end
end
