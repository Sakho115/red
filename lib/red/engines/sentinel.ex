defmodule Red.Sentinel do
  @moduledoc """
  Red.Sentinel Context: Public API for the Virtual Security & Real-Time Node Engine.
  """

  alias Red.Sentinel.{RateLimiter, SessionVault, NodeMonitor, ThreatLog}

  def check_rate(key, max_reqs \\ 100), do: RateLimiter.check_rate(key, max_reqs)
  def revoke_session(session_id), do: SessionVault.revoke_session(session_id)
  def audit_nodes, do: NodeMonitor.audit_nodes()
  def record_threat(type, details), do: ThreatLog.record_threat(type, details)
end
