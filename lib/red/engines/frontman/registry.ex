defmodule Red.Frontman.Registry do
  @moduledoc """
  Registry of component targets and capabilities supported by the Red Frontman virtual engine.
  """

  @components %{
    "feed" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :feed_widget,
      name: "Decentralized Social Feed",
      category: "social",
      description: "Real-time timeline feed with Red Web3 telemetry tracking"
    },
    "token_gate" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :token_gate_widget,
      name: "Token Gate & Passkey Lock",
      category: "auth",
      description: "Gated access control based on passkeys or token credentials"
    },
    "ipfs_vault" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :ipfs_vault_widget,
      name: "IPFS Vault Explorer",
      category: "storage",
      description: "Decentralized IPFS file previewer and version status"
    },
    "chat_pane" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :chat_pane_widget,
      name: "Real-Time Channel Chat",
      category: "messaging",
      description: "Discord-style live channels and direct messaging pane"
    },
    "identity_card" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :identity_card_widget,
      name: "Web3 Identity Card",
      category: "profile",
      description: "Passkey badge, web3 stats, and decentralized user card"
    },
    "thread_discussion" => %{
      module: "RedWeb.Frontman.Web3Components",
      function: :thread_discussion_widget,
      name: "Q&A Discussions Stream",
      category: "forum",
      description: "Reddit-style community forum and thread comments"
    }
  }

  def list_registered_widgets, do: @components
  def lookup(widget_type) when is_binary(widget_type), do: Map.get(@components, widget_type)
end
