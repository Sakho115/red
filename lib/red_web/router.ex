defmodule RedWeb.Router do
  use RedWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RedWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers

    import RedWeb.UserAuth
    plug :fetch_current_user
    plug RedWeb.Plugs.RateLimiter
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", RedWeb do
    pipe_through :api

    get "/health", PageController, :health
  end

  scope "/", RedWeb do
    pipe_through :browser

    get "/landing", PageController, :home
    get "/auth/magic/:token", MagicLinkController, :show
    get "/auth/verify-email/:token", EmailVerificationController, :show
    post "/sign-in", SessionController, :create
    delete "/sign-out", SessionController, :delete

    live_session :public, on_mount: [{RedWeb.UserAuth, :mount_current_user}] do
      live "/sign-up", AuthenticationLive, :sign_up
      live "/sign-in", AuthenticationLive, :new
      live "/passkey/register", RegistrationLive, :new
      live "/reset-password", PasswordResetLive, :new
      live "/reset-password/:token", PasswordResetLive, :edit

      live "/frontman", FrontmanLive, :index
      live "/frontman/:slug", FrontmanLive, :show

      live "/u/:username", ProfileLive.Show, :show
      live "/profile/:username", ProfileLive.Show, :show
      live "/posts/:id", PostLive.Show, :show
    end

    live_session :app_session,
      on_mount: [{RedWeb.UserAuth, :ensure_authenticated}] do
      live "/", FeedLive, :index
      live "/onboarding", OnboardingLive, :index
      live "/explore", ExploreLive, :index
      live "/search", SearchLive, :index
      live "/notifications", NotificationsLive, :index
      live "/events", EventsLive, :index
      live "/marketplace", MarketplaceLive, :index
      live "/opportunities", MarketplaceLive, :opportunities
      live "/vault", VaultLive, :index
      live "/wallet", WalletLive, :index
      live "/governance", GovernanceLive, :index
      live "/settings", SettingsLive, :index

      # Unified workspace routes (threads, projects, DMs, communities, channels)
      live "/threads", AppLive.Index, :threads
      live "/threads/new", AppLive.Index, :threads_new
      live "/threads/:id", AppLive.Index, :threads_show
      live "/threads/:id/edit", AppLive.Index, :threads_edit
      live "/projects", AppLive.Index, :projects
      live "/projects/new", AppLive.Index, :projects_new
      live "/projects/:id", AppLive.Index, :projects_show
      live "/projects/:id/edit", AppLive.Index, :projects_edit
      live "/dms", AppLive.Index, :dms
      live "/dms/:id", AppLive.Index, :dm
      live "/invite/:code", InviteLive, :show

      live "/s/:server_id", AppLive.Index, :server
      live "/s/:server_id/c/:channel_id", AppLive.Index, :channel
    end

    live_session :admin_session,
      on_mount: [{RedWeb.UserAuth, :ensure_admin}] do
      live "/admin", AdminLive, :index
    end
  end

  if Application.compile_env(:red, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: RedWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
