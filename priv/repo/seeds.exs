# Script for populating Project Red with idempotent development and browser-testing data.
#
# Run cleanly multiple times via:
#   mix run priv/repo/seeds.exs

import Ecto.Query

alias Red.Accounts
alias Red.Accounts.{SkillEndorsement, User}
alias Red.Communities
alias Red.Communities.{Channel, Server, ServerMember}
alias Red.Events
alias Red.Events.{EventRegistration, Hackathon}
alias Red.Governance
alias Red.Governance.{Proposal, Vote}
alias Red.Marketplace
alias Red.Marketplace.Listing
alias Red.Messaging
alias Red.Messaging.Message
alias Red.Projects
alias Red.Projects.{CollaborationRequest, Milestone, Project, ProjectAnnouncement, Task}
alias Red.Repo
alias Red.Social
alias Red.Social.{Comment, Discussions, Follow, Post, PostComment, PostReaction, Thread, Timeline}

now = DateTime.utc_now(:second)

ensure_user = fn attrs ->
  email = attrs.email |> String.trim() |> String.downcase()

  case Repo.get_by(User, email: email) do
    %User{} = existing ->
      existing

    nil ->
      {:ok, user} =
        %User{}
        |> User.registration_changeset(attrs)
        |> User.system_changeset(%{
          role: Map.get(attrs, :role, "member"),
          email_verified_at: now,
          onboarding_completed_at: now
        })
        |> Repo.insert()

      user
  end
end

admin =
  ensure_user.(%{
    email: "admin@red.dev",
    username: "red_admin",
    display_name: "Platform Steward",
    password: "Password123!",
    role: "admin",
    bio: "Platform reliability, safety steward, and Zade operations maintainer.",
    location: "UTC",
    programming_languages: ["Elixir", "SQL"],
    skills: ["PostgreSQL", "Incident Response", "Governance"],
    interests: ["Trust & Safety", "Distributed Systems", "Open Source"]
  })

alice =
  ensure_user.(%{
    email: "alice@red.dev",
    username: "alice_dev",
    display_name: "Alice Chen",
    password: "Password123!",
    role: "member",
    bio: "Backend & distributed systems engineer building observability tools in Elixir.",
    location: "Toronto, CA",
    programming_languages: ["Elixir", "Rust", "SQL"],
    skills: ["Elixir", "Phoenix LiveView", "PostgreSQL", "OpenTelemetry"],
    interests: ["Observability", "Developer Tools", "Distributed Systems"]
  })

bob =
  ensure_user.(%{
    email: "bob@red.dev",
    username: "bob_dev",
    display_name: "Bob Rivera",
    password: "Password123!",
    role: "member",
    bio: "Full-stack product engineer focused on accessible interfaces and PWA performance.",
    location: "Austin, US",
    programming_languages: ["TypeScript", "Elixir", "Go"],
    skills: ["Tailwind CSS", "HTML", "Phoenix LiveView", "Accessibility"],
    interests: ["UI Systems", "Open Source", "Web Performance"]
  })

ensure_follow = fn follower, following ->
  if not Repo.exists?(
       from f in Follow, where: f.follower_id == ^follower.id and f.following_id == ^following.id
     ) do
    {:ok, _} = Social.follow_user(follower.id, following.id)
  end
end

ensure_follow.(alice, bob)
ensure_follow.(bob, alice)
ensure_follow.(alice, admin)

if not Repo.exists?(
     from e in SkillEndorsement,
       where: e.endorser_id == ^bob.id and e.user_id == ^alice.id and e.skill == "Elixir"
   ) do
  {:ok, _} = Accounts.endorse_skill(bob.id, alice.id, "Elixir")
end

if not Repo.exists?(
     from e in SkillEndorsement,
       where: e.endorser_id == ^alice.id and e.user_id == ^bob.id and e.skill == "Accessibility"
   ) do
  {:ok, _} = Accounts.endorse_skill(alice.id, bob.id, "Accessibility")
end

ensure_post = fn attrs ->
  case Repo.get_by(Post, user_id: attrs.user_id, body: attrs.body) do
    %Post{} = post ->
      post

    nil ->
      {:ok, post} = Timeline.create_post(attrs)
      post
  end
end

p1 =
  ensure_post.(%{
    user_id: alice.id,
    post_type: "text",
    visibility: "public",
    status: "published",
    body:
      "Shipping cursor pagination and stream updates for #elixir #phoenix feeds. Zero JavaScript bundle bloat so low-memory laptops stay snappy."
  })

ensure_post.(%{
  user_id: alice.id,
  post_type: "build_log",
  visibility: "public",
  status: "published",
  body: "Build Log #1: Switched stream updates to incremental patch inserts in LiveView.",
  code_language: "elixir",
  code_snippet: "stream(socket, :feed_posts, posts, reset: true)"
})

ensure_post.(%{
  user_id: bob.id,
  post_type: "poll",
  visibility: "public",
  status: "published",
  body: "Which developer productivity workflow should we improve first in v1.1?",
  poll_options: ["Project Issue Sync", "Code Snippet Themes", "PWA Offline Drafts"],
  poll_expires_at: DateTime.add(now, 7 * 86_400, :second)
})

if not Repo.exists?(from r in PostReaction, where: r.post_id == ^p1.id and r.user_id == ^bob.id) do
  {:ok, _} = Timeline.toggle_reaction(p1.id, bob.id, "like")
end

bob_comment =
  case Repo.get_by(PostComment, post_id: p1.id, user_id: bob.id) do
    %PostComment{} = existing ->
      existing

    nil ->
      {:ok, c} =
        Timeline.create_post_comment(%{
          post_id: p1.id,
          user_id: bob.id,
          body: "Tried the feed on mobile and scrolling stays smooth even with code blocks."
        })

      c
  end

if not Repo.exists?(
     from c in PostComment,
       where: c.post_id == ^p1.id and c.user_id == ^alice.id and c.parent_id == ^bob_comment.id
   ) do
  {:ok, _} =
    Timeline.create_post_comment(%{
      post_id: p1.id,
      user_id: alice.id,
      parent_id: bob_comment.id,
      body: "Glad to hear! Next up is keyboard shortcut navigation across feed tabs."
    })
end

ensure_project = fn owner, attrs ->
  case Repo.get_by(Project, owner_id: owner.id, name: attrs.name) do
    %Project{} = project ->
      project

    nil ->
      {:ok, project} = Projects.create_project_for_user(attrs, owner.id)
      project
  end
end

proj1 =
  ensure_project.(alice, %{
    name: "OpenTelemetry Elixir Exporter",
    description:
      "Lightweight span and metric exporter built for Phoenix LiveView and Oban pipelines.",
    category: "developer_tools",
    tech_stack: ["Elixir", "Phoenix", "OpenTelemetry", "PostgreSQL"],
    primary_language: "Elixir",
    visibility: "public",
    license: "Apache-2.0",
    status: "building",
    looking_for_developers: true,
    required_skills: ["Elixir", "Telemetry", "PostgreSQL"],
    open_roles: ["Core Maintainer", "Documentation Contributor"]
  })

ensure_project.(bob, %{
  name: "Accessible Design System Kit",
  description:
    "Keyboard-first UI components and light/dark theme tokens tailored for Tailwind CSS v4.",
  category: "frontend",
  tech_stack: ["HTML", "Tailwind CSS", "Phoenix Components"],
  primary_language: "HTML",
  visibility: "public",
  license: "MIT",
  status: "testing",
  looking_for_developers: true,
  required_skills: ["CSS", "Accessibility", "HEEx"],
  open_roles: ["Accessibility Reviewer"]
})

ensure_project.(alice, %{
  name: "Internal Benchmark Suite",
  description: "Private latency regression harness for staging verification.",
  category: "infrastructure",
  tech_stack: ["Elixir", "Benchee"],
  primary_language: "Elixir",
  visibility: "private",
  status: "building",
  looking_for_developers: false
})

m1 =
  case Repo.get_by(Milestone, project_id: proj1.id, title: "v0.1 Span Collector") do
    %Milestone{} = existing ->
      existing

    nil ->
      {:ok, milestone} =
        Projects.create_milestone(%{
          project_id: proj1.id,
          title: "v0.1 Span Collector",
          description:
            "Capture Phoenix router and Ecto query timings without allocation overhead.",
          status: "in_progress",
          due_date: Date.add(Date.utc_today(), 14)
        })

      milestone
  end

if not Repo.exists?(
     from t in Task, where: t.project_id == ^proj1.id and t.title == "Benchmark batch flushing"
   ) do
  {:ok, _} =
    Projects.create_task(%{
      project_id: proj1.id,
      milestone_id: m1.id,
      assignee_id: alice.id,
      title: "Benchmark batch flushing",
      description: "Verify memory ceiling under burst traffic.",
      status: "in_progress",
      priority: "high"
    })
end

if not Repo.exists?(
     from a in ProjectAnnouncement,
       where: a.project_id == ^proj1.id and a.title == "Contributor Guide Published"
   ) do
  {:ok, _} =
    Projects.create_announcement_authorized(proj1.id, alice.id, %{
      title: "Contributor Guide Published",
      body: "Check open tasks under Milestone v0.1 to pick up good first issues."
    })
end

if not Repo.exists?(
     from r in CollaborationRequest,
       where: r.project_id == ^proj1.id and r.applicant_id == ^bob.id
   ) do
  {:ok, _} =
    Projects.request_collaboration(proj1.id, bob.id, %{
      requested_role: "maintainer",
      message: "Would love to help build the telemetry dashboard widgets."
    })
end

qa_title = "How do LiveView streams keep large social feeds fast?"

qa_thread =
  case Repo.get_by(Thread, title: qa_title, author_id: bob.id) do
    %Thread{} = existing ->
      existing

    nil ->
      {:ok, thread} =
        Discussions.create_thread(%{
          title: qa_title,
          category: "architecture",
          type: "question",
          tags: ["liveview", "performance", "elixir"],
          project_id: proj1.id,
          author_id: bob.id,
          content:
            "When rendering infinite feeds in Phoenix LiveView 1.1, how does stream/4 keep BEAM memory bounded?"
        })

      thread
  end

if not Repo.exists?(from c in Comment, where: c.thread_id == ^qa_thread.id) do
  {:ok, answer} =
    Discussions.create_thread_comment_authorized(qa_thread.id, alice, %{
      content:
        "LiveView streams clear items from process assigns right after rendering diffs to the client, while phx-update=\"stream\" preserves existing DOM nodes.",
      code_language: "elixir",
      code_snippet: "socket |> stream(:posts, items, reset: true)"
    })

  {:ok, _} = Discussions.mark_as_solution_authorized(answer.id, bob)
end

ensure_server = fn owner, attrs ->
  case Repo.get_by(Server, name: attrs.name) do
    %Server{} = existing ->
      existing

    nil ->
      {:ok, server} = Communities.create_server(attrs, owner.id)
      server
  end
end

pub_server =
  ensure_server.(alice, %{
    name: "Elixir & BEAM Builders",
    description:
      "Community for developers building resilient web apps, LiveView UIs, and distributed systems.",
    visibility: "public",
    category: "engineering",
    rules: "Be constructive, share reproducible examples, and respect accessibility standards."
  })

ensure_server.(admin, %{
  name: "Distributed Systems Guild",
  description: "Restricted working group for consensus, storage, and reliability discussions.",
  visibility: "restricted",
  category: "systems"
})

if not Repo.exists?(
     from m in ServerMember, where: m.server_id == ^pub_server.id and m.user_id == ^bob.id
   ) do
  {:ok, _} = Communities.join_server(pub_server.id, bob.id)
end

general_channel = Repo.get_by(Channel, server_id: pub_server.id, name: "general")

if general_channel &&
     not Repo.exists?(from m in Message, where: m.channel_id == ^general_channel.id) do
  {:ok, _} =
    Messaging.create_message(%{
      channel_id: general_channel.id,
      user_id: alice.id,
      content: "Welcome to Elixir & BEAM Builders! Share what you are building this week."
    })

  {:ok, _} =
    Messaging.create_message(%{
      channel_id: general_channel.id,
      user_id: bob.id,
      content: "Working on keyboard navigation and WCAG contrast tokens for the component kit."
    })
end

{:ok, dm_channel} = Communities.get_or_create_dm_channel(alice.id, bob.id)

if not Repo.exists?(from m in Message, where: m.channel_id == ^dm_channel.id) do
  {:ok, _} =
    Messaging.create_message(%{
      channel_id: dm_channel.id,
      user_id: alice.id,
      content: "Hey Bob! Thanks for testing the OpenTelemetry span metrics layout."
    })

  {:ok, _} =
    Messaging.create_message(%{
      channel_id: dm_channel.id,
      user_id: bob.id,
      content: "Anytime! I just submitted a collaboration request on the project workspace."
    })
end

proposal_title = "Adopt WCAG AA contrast checks for all new UI components"

proposal =
  case Repo.get_by(Proposal, title: proposal_title) do
    %Proposal{} = existing ->
      existing

    nil ->
      {:ok, created} =
        Governance.create_proposal(alice, %{
          title: proposal_title,
          description:
            "Require accessible color tokens, focus states, and keyboard navigation on every new LiveView component.",
          category: "design",
          options: ["Approve", "Request Changes", "Abstain"],
          closes_at: DateTime.add(now, 14 * 86_400, :second)
        })

      created
  end

for {voter, opt} <- [{alice, 0}, {bob, 0}] do
  if not Repo.exists?(
       from v in Vote, where: v.proposal_id == ^proposal.id and v.voter_id == ^voter.id
     ) do
    {:ok, _} = Governance.cast_vote(proposal.id, voter, opt)
  end
end

if not Repo.exists?(
     from l in Listing,
       where: l.seller_id == ^alice.id and l.title == "Phoenix LiveView Telemetry Charts"
   ) do
  {:ok, _} =
    Marketplace.create_listing(%{
      seller_id: alice.id,
      project_id: proj1.id,
      title: "Phoenix LiveView Telemetry Charts",
      description:
        "Looking for an open-source contributor to help build lightweight SVG chart helpers.",
      price_or_exchange: "Open Source Contributor Credit",
      status: "open",
      category: "open_source",
      tags: ["elixir", "liveview", "svg"],
      is_open_source: true,
      location: "Remote"
    })
end

hackathon =
  case Repo.get_by(Hackathon, title: "Weekend Accessibility & Performance Sprint") do
    %Hackathon{} = existing ->
      existing

    nil ->
      {:ok, event} =
        Events.create_hackathon(%{
          title: "Weekend Accessibility & Performance Sprint",
          event_type: "hackathon",
          description:
            "48-hour community sprint focused on PWA responsiveness, screen-reader labels, and query efficiency.",
          location: "Online · Main Stage",
          is_online: true,
          organizer_id: admin.id,
          project_id: proj1.id,
          start_date: DateTime.add(now, 3 * 86_400, :second),
          end_date: DateTime.add(now, 5 * 86_400, :second)
        })

      event
  end

for participant <- [alice, bob] do
  if not Repo.exists?(
       from r in EventRegistration,
         where: r.hackathon_id == ^hackathon.id and r.user_id == ^participant.id
     ) do
    {:ok, _} = Events.register_for_event(hackathon.id, participant.id)
  end
end

IO.puts("Project Red seeds ensured cleanly (admin@red.dev, alice@red.dev, bob@red.dev).")
