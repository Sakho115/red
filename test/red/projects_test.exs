defmodule Red.ProjectsTest do
  use Red.DataCase

  alias Red.Projects

  describe "projects" do
    alias Red.Projects.Project

    import Red.ProjectsFixtures

    @invalid_attrs %{name: nil, description: nil}

    test "list_projects/0 returns all projects" do
      project = project_fixture()
      assert Projects.list_projects() == [project]
    end

    test "get_project!/1 returns the project with given id" do
      project = project_fixture()
      assert Projects.get_project!(project.id) == project
    end

    test "create_project/1 with valid data creates a project" do
      valid_attrs = %{name: "some name", description: "some description"}

      assert {:ok, %Project{} = project} = Projects.create_project(valid_attrs)
      assert project.name == "some name"
      assert project.description == "some description"
    end

    test "create_project/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Projects.create_project(@invalid_attrs)
    end

    test "update_project/2 with valid data updates the project" do
      project = project_fixture()
      update_attrs = %{name: "some updated name", description: "some updated description"}

      assert {:ok, %Project{} = project} = Projects.update_project(project, update_attrs)
      assert project.name == "some updated name"
      assert project.description == "some updated description"
    end

    test "update_project/2 with invalid data returns error changeset" do
      project = project_fixture()
      assert {:error, %Ecto.Changeset{}} = Projects.update_project(project, @invalid_attrs)
      assert project == Projects.get_project!(project.id)
    end

    test "delete_project/1 deletes the project" do
      project = project_fixture()
      assert {:ok, %Project{}} = Projects.delete_project(project)
      assert_raise Ecto.NoResultsError, fn -> Projects.get_project!(project.id) end
    end

    test "change_project/1 returns a project changeset" do
      project = project_fixture()
      assert %Ecto.Changeset{} = Projects.change_project(project)
    end
  end

  describe "project_members" do
    alias Red.Projects.ProjectMember

    import Red.ProjectsFixtures

    @invalid_attrs %{role: nil}

    test "list_project_members/0 returns all project_members" do
      project_member = project_member_fixture()
      assert Projects.list_project_members() == [project_member]
    end

    test "get_project_member!/1 returns the project_member with given id" do
      project_member = project_member_fixture()
      assert Projects.get_project_member!(project_member.id) == project_member
    end

    test "create_project_member/1 with valid data creates a project_member" do
      project = project_fixture()
      user = Red.AccountsFixtures.user_fixture()
      valid_attrs = %{role: "editor", project_id: project.id, user_id: user.id}

      assert {:ok, %ProjectMember{} = project_member} =
               Projects.create_project_member(valid_attrs)

      assert project_member.role == "editor"
    end

    test "create_project_member/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Projects.create_project_member(@invalid_attrs)
    end

    test "update_project_member/2 with valid data updates the project_member" do
      project_member = project_member_fixture()
      update_attrs = %{role: "admin"}

      assert {:ok, %ProjectMember{} = project_member} =
               Projects.update_project_member(project_member, update_attrs)

      assert project_member.role == "admin"
    end

    test "update_project_member/2 with invalid data returns error changeset" do
      project_member = project_member_fixture()

      assert {:error, %Ecto.Changeset{}} =
               Projects.update_project_member(project_member, @invalid_attrs)

      assert project_member == Projects.get_project_member!(project_member.id)
    end

    test "delete_project_member/1 deletes the project_member" do
      project_member = project_member_fixture()
      assert {:ok, %ProjectMember{}} = Projects.delete_project_member(project_member)
      assert_raise Ecto.NoResultsError, fn -> Projects.get_project_member!(project_member.id) end
    end

    test "change_project_member/1 returns a project_member changeset" do
      project_member = project_member_fixture()
      assert %Ecto.Changeset{} = Projects.change_project_member(project_member)
    end
  end

  describe "workspace collaboration, visibility, and filters" do
    import Red.AccountsFixtures
    import Red.ProjectsFixtures

    test "list_visible_projects/2 hides private projects and supports rich filters" do
      owner = user_fixture()
      outsider = user_fixture()

      private_proj =
        project_fixture(
          owner_id: owner.id,
          name: "Secret Internal Tool",
          visibility: "private",
          primary_language: "Elixir"
        )

      public_proj =
        project_fixture(
          owner_id: owner.id,
          name: "Open Phoenix Kit",
          visibility: "public",
          status: "building",
          category: "devtools",
          primary_language: "Elixir",
          tech_stack: ["Phoenix", "LiveView"],
          required_skills: ["Ecto"],
          looking_for_developers: true
        )

      owner_visible = Projects.list_visible_projects(owner.id) |> Enum.map(& &1.id)
      outsider_visible = Projects.list_visible_projects(outsider.id) |> Enum.map(& &1.id)

      assert private_proj.id in owner_visible
      assert public_proj.id in owner_visible
      refute private_proj.id in outsider_visible
      assert public_proj.id in outsider_visible

      filtered =
        Projects.list_visible_projects(outsider.id,
          primary_language: "Elixir",
          tech: "LiveView",
          open_only: true
        )

      assert Enum.map(filtered, & &1.id) == [public_proj.id]
    end

    test "enforces RBAC on updates, deletes, milestones, tasks, invites, and announcements" do
      owner = user_fixture()
      dev = user_fixture(%{username: "collab_dev"})
      outsider = user_fixture()

      project =
        project_fixture(owner_id: owner.id, looking_for_developers: true, visibility: "public")

      assert {:error, :unauthorized} =
               Projects.update_project_authorized(project, outsider.id, %{name: "Hacked"})

      assert {:error, :unauthorized} = Projects.delete_project_authorized(project, outsider.id)

      assert {:ok, inv} =
               Projects.invite_contributor(project.id, owner.id, dev.username, "editor")

      assert {:ok, _} = Projects.respond_to_invitation(inv.id, dev.id, "accepted")
      assert Projects.RBAC.can?(project.id, dev.id, "editor")

      assert {:ok, milestone} =
               Projects.create_milestone_authorized(project.id, dev.id, %{title: "v1.0"})

      assert {:ok, task} =
               Projects.create_task_authorized(project.id, dev.id, %{
                 title: "Ship CI",
                 milestone_id: milestone.id
               })

      assert {:ok, updated_task} =
               Projects.update_task_status_authorized(task.id, dev.id, "done")

      assert updated_task.status == "done"

      {:ok, :followed} = Projects.toggle_follow_project(project.id, outsider.id)
      assert Projects.count_project_followers(project.id) == 1

      assert {:ok, _ann} =
               Projects.create_announcement_authorized(project.id, dev.id, %{
                 title: "Alpha live",
                 body: "First public milestone shipped."
               })

      assert length(Projects.list_project_announcements(project.id)) == 1
      assert Projects.list_project_activities(project.id) != []

      assert {:ok, req} =
               Projects.request_collaboration(project.id, outsider.id, %{
                 "requested_role" => "contributor",
                 "message" => "I can help with tests"
               })

      assert {:error, :unauthorized} =
               Projects.review_collaboration_request(req.id, dev.id, "approved")

      assert {:ok, reviewed} =
               Projects.review_collaboration_request(req.id, owner.id, "approved")

      assert reviewed.status == "approved"
      assert Projects.RBAC.can?(project.id, outsider.id, "editor")
    end
  end
end
