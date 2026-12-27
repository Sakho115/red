defmodule Red.Frontman.Compiler do
  @moduledoc """
  Compiles declarative Red Frontman layout trees into executable HEEx render nodes.
  """
  alias Red.Frontman.Registry

  def compile_layout(%{tree_schema: tree_schema, widgets: widgets}) when is_map(tree_schema) do
    layout_type = Map.get(tree_schema, "type", "four_pane")
    title = Map.get(tree_schema, "title", "Red Web3 Social Hub")

    compiled_widgets =
      (widgets || [])
      |> Enum.sort_by(&Map.get(&1, :position, 0))
      |> Enum.map(&compile_widget/1)

    %{
      type: layout_type,
      title: title,
      widgets: compiled_widgets,
      grid_cols: Map.get(tree_schema, "grid_cols", 12),
      compiled_at: DateTime.utc_now()
    }
  end

  def compile_layout(widgets) when is_list(widgets) do
    compile_layout(%{tree_schema: %{"type" => "four_pane"}, widgets: widgets})
  end

  def compile_widget(%Red.Frontman.Widget{widget_type: type, position: pos, config: cfg}) do
    reg = Registry.lookup(type) || %{name: type, category: "general"}

    %{
      id: "widget_#{type}_#{pos}",
      widget_type: type,
      name: Map.get(reg, :name, type),
      category: Map.get(reg, :category, "general"),
      position: pos,
      config: cfg || %{}
    }
  end

  def compile_widget(%{widget_type: type} = widget_map) do
    pos = Map.get(widget_map, :position, 0)
    cfg = Map.get(widget_map, :config, %{})
    reg = Registry.lookup(type) || %{name: type, category: "general"}

    %{
      id: "widget_#{type}_#{pos}",
      widget_type: type,
      name: Map.get(reg, :name, type),
      category: Map.get(reg, :category, "general"),
      position: pos,
      config: cfg
    }
  end

  def default_web3_layout do
    %{
      tree_schema: %{
        "type" => "four_pane",
        "title" => "Red Web3 Social Command",
        "grid_cols" => 12
      },
      widgets: [
        %{widget_type: "identity_card", position: 1, config: %{"show_passkey_badge" => true}},
        %{widget_type: "feed", position: 2, config: %{"title" => "Decentralized Feed"}},
        %{widget_type: "token_gate", position: 3, config: %{"gate_title" => "Passkey Gated VIP"}},
        %{widget_type: "chat_pane", position: 4, config: %{"channel" => "general"}},
        %{widget_type: "ipfs_vault", position: 5, config: %{"show_pinning" => true}},
        %{widget_type: "thread_discussion", position: 6, config: %{"max_threads" => 5}}
      ]
    }
  end
end
