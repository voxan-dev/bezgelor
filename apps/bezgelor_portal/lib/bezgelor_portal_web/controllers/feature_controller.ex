defmodule BezgelorPortalWeb.FeatureController do
  use BezgelorPortalWeb, :controller

  alias BezgelorPortalWeb.{InstanceCatalog, Races}

  @doc """
  Renders the features overview page.
  """
  def index(conn, _params) do
    render_page(
      conn,
      :index,
      "Features",
      "What Bezgelor has built so far: races, classes, combat, housing, paths and group content, each with its status."
    )
  end

  @doc """
  Renders the races feature page.
  """
  def races(conn, _params) do
    render_page(
      conn,
      :races,
      "Playable races · Features",
      "The eight playable races and the classes each can be, read from the game's character creation table.",
      exiles: Races.exiles(),
      dominion: Races.dominion()
    )
  end

  @doc """
  Renders the classes feature page.
  """
  def classes(conn, _params) do
    render_page(
      conn,
      :classes,
      "Combat classes · Features",
      "The six classes and how far their abilities are built."
    )
  end

  @doc """
  Renders the combat feature page.
  """
  def combat(conn, _params) do
    render_page(
      conn,
      :combat,
      "Action combat · Features",
      "Telegraph combat, interrupt armor and the Limited Action Set, and how far Bezgelor has built them."
    )
  end

  @doc """
  Renders the housing feature page.
  """
  def housing(conn, _params) do
    render_page(
      conn,
      :housing,
      "Player housing · Features",
      "Sky plots, decor, neighbours and plugs: what housing does in Bezgelor today."
    )
  end

  @doc """
  Renders the paths feature page.
  """
  def paths(conn, _params) do
    render_page(
      conn,
      :paths,
      "Paths · Features",
      "Explorer, Soldier, Scientist and Settler: the mission kinds built in Bezgelor."
    )
  end

  @doc """
  Renders the dungeons feature page.
  """
  def dungeons(conn, _params) do
    render_page(
      conn,
      :dungeons,
      "Dungeons and raids · Features",
      "The dungeons, adventures, expeditions, raids and world bosses in the game so far.",
      dungeons: InstanceCatalog.dungeons(),
      adventures: InstanceCatalog.adventures(),
      expeditions: InstanceCatalog.expeditions(),
      raids: InstanceCatalog.raids(),
      world_bosses: InstanceCatalog.world_bosses()
    )
  end

  defp render_page(conn, template, title, description, extra \\ []) do
    conn
    |> assign(:page_title, title)
    |> assign(:meta_description, description)
    |> render(template, [current_account: conn.assigns[:current_account]] ++ extra)
  end
end
