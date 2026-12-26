defmodule Red.GovernanceTest do
  use Red.DataCase

  import Red.AccountsFixtures
  import Red.CommunitiesFixtures

  alias Red.Governance

  describe "off-chain proposals and voting" do
    test "creates proposals, prevents duplicate votes, tallies results, and closes proposals" do
      author = user_fixture()
      voter = user_fixture()
      server = server_fixture(owner_id: author.id)

      assert {:ok, proposal} =
               Governance.create_proposal(author, %{
                 "server_id" => server.id,
                 "title" => "Adopt Monthly Architecture Calls",
                 "description" => "Hold open office hours on first Mondays.",
                 "category" => "policy",
                 "options" => "Approve, Reject, Abstain"
               })

      assert proposal.options == ["Approve", "Reject", "Abstain"]

      assert {:ok, _vote} = Governance.cast_vote(proposal.id, voter, 0)
      assert {:error, %Ecto.Changeset{}} = Governance.cast_vote(proposal.id, voter, 1)

      assert {:error, :unauthorized} = Governance.close_proposal_authorized(proposal.id, voter)
      assert {:ok, closed} = Governance.close_proposal_authorized(proposal.id, author)
      assert closed.status == "closed"
      assert {:error, :proposal_closed} = Governance.cast_vote(proposal.id, author, 0)

      reloaded = Governance.list_proposals() |> Enum.find(&(&1.id == proposal.id))
      tally = Governance.tally_votes(reloaded)
      assert Enum.find(tally, &(&1.label == "Approve")).count == 1
    end
  end
end
