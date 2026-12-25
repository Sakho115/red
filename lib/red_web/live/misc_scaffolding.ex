# Channel Settings
defmodule RedWeb.SettingsLive.Channel.Overview do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Channel Overview" />
    """
  end
end

defmodule RedWeb.SettingsLive.Channel.Permissions do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Permissions" />
    """
  end
end

defmodule RedWeb.SettingsLive.Channel.Integrations do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Integrations" />
    """
  end
end

defmodule RedWeb.SettingsLive.Channel.Invites do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Invites" />
    """
  end
end

# Integrations
defmodule RedWeb.IntegrationLive.AppDirectory do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="App Directory" type="grid" />
    """
  end
end

defmodule RedWeb.IntegrationLive.BotManagement do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.chat_placeholder title="Bot Management" />
    """
  end
end

defmodule RedWeb.IntegrationLive.Settings do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Integration Settings" />
    """
  end
end

# Notifications
defmodule RedWeb.NotificationLive.Inbox do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Inbox" />
    """
  end
end

defmodule RedWeb.NotificationLive.Mentions do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Mentions Feed" />
    """
  end
end

# Events & Activities
defmodule RedWeb.EventLive.Index do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Events" type="grid" opacity="0.5" />
    """
  end
end

defmodule RedWeb.ActivityLive.Index do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.list_placeholder title="Activity Panel" />
    """
  end
end

# Monetization
defmodule RedWeb.MonetizationLive.Subscription do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder
      title="Premium Subscription"
      description="Upgrade to unlock more engineering power."
    />
    """
  end
end

defmodule RedWeb.MonetizationLive.Upgrade do
  use RedWeb, :live_view
  import RedWeb.PlaceholderComponents

  @impl true
  def render(assigns) do
    ~H"""
    <.settings_placeholder title="Upgrade Server" />
    """
  end
end
