defmodule Red.Sentinel.ThreatLog do
  @moduledoc """
  Structured security threat logger for Sentinel.
  Logs warnings and records entries in `Red.Zade.AuditVault`.
  """
  require Logger

  alias Red.Zade.AuditVault

  def record_threat(type, details) do
    Logger.warning("[Sentinel Threat] #{type}: #{inspect(details)}")

    if Process.whereis(AuditVault) do
      AuditVault.record(
        :security_threat,
        :sentinel,
        %{type: to_string(type), details: details},
        :failed,
        "sentinel"
      )
    end

    {:ok,
     %{
       id: "threat_" <> Ecto.ULID.generate(),
       type: type,
       details: details,
       recorded_at: DateTime.utc_now(:second)
     }}
  end
end
