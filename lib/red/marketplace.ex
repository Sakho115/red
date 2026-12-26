defmodule Red.Marketplace do
  @moduledoc """
  The Marketplace context.
  """

  import Ecto.Query, warn: false
  alias Red.Repo

  alias Red.Marketplace.Listing

  @doc """
  Returns the list of listings.

  ## Examples

      iex> list_listings()
      [%Listing{}, ...]

  """
  def list_listings do
    Repo.all(Listing)
  end

  @doc """
  Gets a single listing.

  Raises `Ecto.NoResultsError` if the Listing does not exist.

  ## Examples

      iex> get_listing!(123)
      %Listing{}

      iex> get_listing!(456)
      ** (Ecto.NoResultsError)

  """
  def get_listing!(id), do: Repo.get!(Listing, id)

  @doc """
  Creates a listing.

  ## Examples

      iex> create_listing(%{field: value})
      {:ok, %Listing{}}

      iex> create_listing(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_listing(attrs) do
    %Listing{}
    |> Listing.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a listing.

  ## Examples

      iex> update_listing(listing, %{field: new_value})
      {:ok, %Listing{}}

      iex> update_listing(listing, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_listing(%Listing{} = listing, attrs) do
    listing
    |> Listing.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a listing.

  ## Examples

      iex> delete_listing(listing)
      {:ok, %Listing{}}

      iex> delete_listing(listing)
      {:error, %Ecto.Changeset{}}

  """
  def delete_listing(%Listing{} = listing) do
    Repo.delete(listing)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking listing changes.

  ## Examples

      iex> change_listing(listing)
      %Ecto.Changeset{data: %Listing{}}

  """
  def change_listing(%Listing{} = listing, attrs \\ %{}) do
    Listing.changeset(listing, attrs)
  end

  alias Red.Marketplace.{OpportunityApplication, SavedOpportunity}
  alias Red.Notifications
  alias Red.Social.Timeline

  @doc """
  Lists developer opportunities and resources with optional filters.
  Supports `:category`, `:search`, `:tag`, `:hide_expired`, and `:saved_by`.
  """
  def list_listings_filtered(opts \\ []) do
    now = DateTime.utc_now()
    category = Keyword.get(opts, :category)
    search = Keyword.get(opts, :search)
    tag = Keyword.get(opts, :tag)
    hide_expired = Keyword.get(opts, :hide_expired, false)
    saved_by = Keyword.get(opts, :saved_by)

    base =
      from(l in Listing,
        order_by: [desc: l.inserted_at, desc: l.id],
        preload: [:seller, :project]
      )

    query =
      base
      |> maybe_filter_listing_category(category)
      |> maybe_filter_listing_search(search)
      |> maybe_filter_listing_tag(tag)
      |> maybe_filter_listing_expired(hide_expired, now)
      |> maybe_filter_listing_saved(saved_by)

    Repo.all(query)
  end

  defp maybe_filter_listing_category(q, cat) when cat in [nil, "", "all"], do: q
  defp maybe_filter_listing_category(q, cat), do: from(l in q, where: l.category == ^cat)

  defp maybe_filter_listing_search(q, term) when term in [nil, ""], do: q

  defp maybe_filter_listing_search(q, term) do
    pattern = "%#{String.trim(term)}%"

    from(l in q,
      where:
        ilike(l.title, ^pattern) or ilike(l.description, ^pattern) or
          ilike(l.price_or_exchange, ^pattern)
    )
  end

  defp maybe_filter_listing_tag(q, tag) when tag in [nil, ""], do: q

  defp maybe_filter_listing_tag(q, tag) do
    normalized = String.trim(tag)
    from(l in q, where: ^normalized in l.tags)
  end

  defp maybe_filter_listing_expired(q, true, now) do
    from(l in q, where: is_nil(l.expires_at) or l.expires_at >= ^now)
  end

  defp maybe_filter_listing_expired(q, _, _), do: q

  defp maybe_filter_listing_saved(q, nil), do: q

  defp maybe_filter_listing_saved(q, user_id) do
    from(l in q,
      join: s in SavedOpportunity,
      on: s.listing_id == l.id,
      where: s.user_id == ^user_id
    )
  end

  @doc """
  Deletes a listing if `actor_id` is the owner (or returns `{:error, :unauthorized}`).
  """
  def delete_listing_authorized(%Listing{seller_id: seller_id} = listing, actor_id)
      when seller_id == actor_id do
    Repo.delete(listing)
  end

  def delete_listing_authorized(%Listing{}, _actor_id), do: {:error, :unauthorized}

  @doc """
  Toggles saving an opportunity/listing for `user_id`.
  """
  def toggle_save_opportunity(listing_id, user_id) do
    case Repo.get_by(SavedOpportunity, listing_id: listing_id, user_id: user_id) do
      nil ->
        %SavedOpportunity{}
        |> SavedOpportunity.changeset(%{listing_id: listing_id, user_id: user_id})
        |> Repo.insert()
        |> case do
          {:ok, _} -> {:ok, :saved}
          err -> err
        end

      saved ->
        Repo.delete(saved)
        {:ok, :unsaved}
    end
  end

  def saved_opportunity_ids(nil), do: MapSet.new()

  def saved_opportunity_ids(user_id) do
    from(s in SavedOpportunity, where: s.user_id == ^user_id, select: s.listing_id)
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Submits an application / expression of interest for an opportunity listing.
  """
  def apply_to_opportunity(listing_id, applicant_id, attrs) do
    listing = get_listing!(listing_id)

    cond do
      listing.seller_id == applicant_id ->
        {:error, :cannot_apply_own_listing}

      not is_nil(listing.expires_at) and
          DateTime.compare(listing.expires_at, DateTime.utc_now()) == :lt ->
        {:error, :expired}

      true ->
        merged =
          attrs
          |> Map.new(fn {k, v} -> {to_string(k), v} end)
          |> Map.put("listing_id", listing.id)
          |> Map.put("applicant_id", applicant_id)
          |> Map.put("status", "pending")

        case %OpportunityApplication{}
             |> OpportunityApplication.changeset(merged)
             |> Repo.insert() do
          {:ok, application} ->
            if listing.seller_id do
              Notifications.notify_for_event(listing.seller_id, :project_update, %{
                actor_id: applicant_id,
                title: "New interest in #{listing.title}",
                body: String.slice(application.message || "", 0, 120),
                link: "/marketplace"
              })
            end

            {:ok, application}

          error ->
            error
        end
    end
  end

  def applied_listing_ids(nil), do: MapSet.new()

  def applied_listing_ids(user_id) do
    from(a in OpportunityApplication, where: a.applicant_id == ^user_id, select: a.listing_id)
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Lists applications for listings owned by `seller_id`.
  """
  def list_applications_for_seller(seller_id) do
    from(a in OpportunityApplication,
      join: l in Listing,
      on: l.id == a.listing_id,
      where: l.seller_id == ^seller_id,
      order_by: [desc: a.inserted_at],
      preload: [:applicant, :listing]
    )
    |> Repo.all()
  end

  @doc """
  Updates the status of an opportunity application (seller-authorized).
  """
  def review_application(application_id, reviewer_id, status)
      when status in ~w(reviewed accepted declined) do
    app = Repo.get!(OpportunityApplication, application_id) |> Repo.preload(:listing)

    if app.listing && app.listing.seller_id == reviewer_id do
      case app |> OpportunityApplication.changeset(%{status: status}) |> Repo.update() do
        {:ok, updated} ->
          Notifications.notify_for_event(updated.applicant_id, :project_update, %{
            actor_id: reviewer_id,
            title: "Application #{status} for #{app.listing.title}",
            body: "Your interest submission was marked as #{status}.",
            link: "/marketplace"
          })

          {:ok, updated}

        error ->
          error
      end
    else
      {:error, :unauthorized}
    end
  end

  @doc """
  Reports a suspicious opportunity or resource listing for moderator review.
  """
  def report_listing(listing_id, reporter_id, reason) do
    Timeline.create_report(%{
      reporter_id: reporter_id,
      target_type: "listing",
      target_id: listing_id,
      reason: reason
    })
  end
end
