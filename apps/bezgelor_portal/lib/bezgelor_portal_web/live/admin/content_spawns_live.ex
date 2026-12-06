defmodule BezgelorPortalWeb.Admin.ContentSpawnsLive do
  @moduledoc """
  The content editor for the server's own spawns and moves (`BezgelorData.CustomSpawns`,
  `priv/custom/spawns.json` of `bezgelor_data`):

    * **Spawns**: units added to an open world. Find the creature by name or id, take the
      position from a character of yours that is in the game, say why it is there (provenance and
      basis). Saving writes the file and brings the running zones in line at once
      (`BezgelorWorld.Portal.apply_custom_spawns/1`): no restart.
    * **Existing NPCs**: edits of units the world already has: pick one near your character, then
      move it, turn it, give it another level, faction, respawn or look, or take it out. Saved
      edits reach the running zones at once, as the spawns do.
    * **Changes**: the file's uncommitted diff, a commit of that file alone into the server's git
      checkout (author from the checkout's git configuration), and a push.

  Viewing needs `content.view`; saving, applying and committing need `content.edit` and the editor
  switched on (`config :bezgelor_portal, content_editor: true`, set in `config/dev.exs`): a release
  has no checkout to write to. Every save, delete and commit is written to the admin audit log.
  """
  use BezgelorPortalWeb, :live_view

  alias BezgelorData.CustomSpawns
  alias BezgelorDb.Authorization
  alias BezgelorPortal.{ContentGit, ContentLookup}
  alias BezgelorWorld.Portal

  @tabs ~w(spawns moves changes)a
  @near_radius 15.0

  @impl true
  def mount(_params, _session, socket) do
    account = socket.assigns.current_account
    can_edit = Authorization.has_permission?(account, "content.edit") and ContentGit.enabled?()

    {:ok,
     socket
     |> assign(
       page_title: "Content: Spawns",
       tabs: @tabs,
       tab: :spawns,
       can_edit: can_edit,
       enabled: ContentGit.enabled?(),
       file: CustomSpawns.path(),
       world_filter: "",
       form: nil,
       form_kind: nil,
       creature_results: [],
       nearby: [],
       nearby_location: nil,
       last_apply: nil,
       diff: nil,
       commit_message: ""
     )
     |> load_doc()
     |> load_characters()
     |> load_git(), layout: {BezgelorPortalWeb.Layouts, :admin}}
  end

  # -- loading ---------------------------------------------------------------------------

  defp load_doc(socket) do
    case CustomSpawns.read() do
      {:ok, doc} ->
        assign(socket, doc: doc, read_error: nil)

      {:error, error} ->
        assign(socket, doc: CustomSpawns.empty(), read_error: inspect(error))
    end
  end

  defp load_characters(socket) do
    account_id = socket.assigns.current_account.id
    mine = Enum.filter(Portal.list_online_players(), &(&1.account_id == account_id))
    assign(socket, characters: mine)
  end

  defp load_git(socket) do
    file = socket.assigns.file

    assign(socket,
      git_info: ok_or_nil(ContentGit.info(file)),
      git_status:
        case ContentGit.status(file) do
          {:ok, status} -> status
          {:error, reason} -> {:error, reason}
        end
    )
  end

  defp ok_or_nil({:ok, v}), do: v
  defp ok_or_nil(_), do: nil

  # -- events: navigation ----------------------------------------------------------------

  @impl true
  def handle_event("tab", %{"tab" => tab}, socket) do
    tab = Enum.find(@tabs, :spawns, &(Atom.to_string(&1) == tab))
    socket = assign(socket, tab: tab, form: nil, form_kind: nil, creature_results: [])
    socket = if tab == :changes, do: socket |> load_git() |> load_diff(), else: socket
    {:noreply, socket}
  end

  def handle_event("filter", %{"world" => world}, socket),
    do: {:noreply, assign(socket, world_filter: String.trim(world))}

  def handle_event("refresh_characters", _params, socket),
    do: {:noreply, load_characters(socket)}

  def handle_event("cancel", _params, socket),
    do: {:noreply, assign(socket, form: nil, form_kind: nil, creature_results: [])}

  # -- events: spawn form ----------------------------------------------------------------

  def handle_event("new_spawn", _params, socket) do
    form = %{
      "id" => "",
      "world_id" => socket.assigns.world_filter,
      "creature_id" => "",
      "creature_query" => "",
      "x" => "",
      "y" => "",
      "z" => "",
      "yaw" => "0",
      "level" => "",
      "faction" => "",
      "respawn_s" => "300",
      "entity_type" => Integer.to_string(CustomSpawns.default_entity_type()),
      "provenance" => "guess",
      "basis" => ""
    }

    {:noreply, assign(socket, form: form, form_kind: :spawn, creature_results: [])}
  end

  def handle_event("new_move", _params, socket) do
    {:noreply, assign(socket, form: blank_move(socket.assigns.world_filter), form_kind: :move)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    doc = socket.assigns.doc

    socket =
      cond do
        e = Enum.find(doc["spawns"], &(&1["id"] == id)) ->
          assign(socket,
            form: spawn_form_params(e),
            form_kind: :spawn,
            tab: :spawns,
            creature_results: []
          )

        e = Enum.find(doc["moves"], &(&1["id"] == id)) ->
          assign(socket, form: move_form_params(e), form_kind: :move, tab: :moves)

        true ->
          put_flash(socket, :error, "Entry #{id} not found")
      end

    {:noreply, socket}
  end

  def handle_event("form_change", %{"entry" => params}, socket) do
    form = Map.merge(socket.assigns.form || %{}, params)

    results =
      if socket.assigns.form_kind == :spawn and
           params["creature_query"] != (socket.assigns.form || %{})["creature_query"],
         do: ContentLookup.find_creatures(params["creature_query"]),
         else: socket.assigns.creature_results

    {:noreply, assign(socket, form: form, creature_results: results)}
  end

  def handle_event("pick_creature", %{"id" => id}, socket) do
    form = Map.merge(socket.assigns.form, %{"creature_id" => id, "creature_query" => ""})
    {:noreply, assign(socket, form: form, creature_results: [])}
  end

  def handle_event("use_location", %{"character_id" => cid}, socket) do
    with {cid, ""} <- Integer.parse(cid),
         {:ok, loc} <- Portal.character_location(cid) do
      {x, y, z} = loc.position
      [x, y, z] = CustomSpawns.round_vector([x, y, z])
      yaw = Float.round(loc.yaw * 180 / :math.pi(), 1)

      form =
        case socket.assigns.form_kind do
          :move ->
            Map.merge(socket.assigns.form, %{"to_x" => "#{x}", "to_y" => "#{y}", "to_z" => "#{z}"})

          _ ->
            Map.merge(socket.assigns.form, %{
              "world_id" => "#{loc.world_id}",
              "x" => "#{x}",
              "y" => "#{y}",
              "z" => "#{z}",
              "yaw" => "#{yaw}"
            })
        end

      {:noreply, assign(socket, form: form)}
    else
      {:error, reason} -> {:noreply, put_flash(socket, :error, "No position: #{reason}")}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("save", %{"entry" => params}, socket) do
    form = Map.merge(socket.assigns.form, params)

    case socket.assigns.form_kind do
      :spawn -> save(socket, "spawns", spawn_entry(form, socket.assigns.doc), form)
      :move -> save(socket, "moves", move_entry(form, socket.assigns.doc), form)
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    if socket.assigns.can_edit do
      doc = CustomSpawns.delete(socket.assigns.doc, id)

      case CustomSpawns.write(doc) do
        :ok ->
          audit(socket, "content.delete", %{id: id})

          {:noreply,
           socket
           |> assign(doc: doc, form: nil, form_kind: nil)
           |> apply_live()
           |> load_git()
           |> put_flash(:info, "Deleted #{id}")}

        {:error, problems} ->
          {:noreply, put_flash(socket, :error, problem_text(problems))}
      end
    else
      {:noreply, put_flash(socket, :error, "Editing is not available")}
    end
  end

  # -- events: moves from nearby units ---------------------------------------------------

  def handle_event("nearby", %{"character_id" => cid}, socket) do
    with {cid, ""} <- Integer.parse(cid),
         {:ok, loc} <- Portal.character_location(cid) do
      nearby =
        loc.world_id
        |> Portal.spawns_near(loc.position, @near_radius)
        |> Enum.reject(& &1.custom_id)
        |> Enum.take(30)

      {:noreply, assign(socket, nearby: nearby, nearby_location: loc)}
    else
      {:error, reason} -> {:noreply, put_flash(socket, :error, "No position: #{reason}")}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("move_nearby", %{"index" => index, "how" => how}, socket) do
    %{nearby: nearby, nearby_location: loc} = socket.assigns

    case Enum.at(nearby, String.to_integer(index)) do
      nil ->
        {:noreply, socket}

      %{custom_edit: id} when is_binary(id) ->
        handle_event("edit", %{"id" => id}, socket)

      unit ->
        [fx, fy, fz] = CustomSpawns.round_vector(unit.position)
        [tx, ty, tz] = CustomSpawns.round_vector(loc.position)
        here = how == "here"

        form =
          Map.merge(blank_move("#{loc.world_id}"), %{
            "creature_id" => "#{unit.creature_id}",
            "from_x" => "#{fx}",
            "from_y" => "#{fy}",
            "from_z" => "#{fz}",
            "to_x" => if(here, do: "#{tx}", else: ""),
            "to_y" => if(here, do: "#{ty}", else: ""),
            "to_z" => if(here, do: "#{tz}", else: ""),
            "retire" => to_string(how == "remove"),
            "current" => current_values(unit)
          })

        {:noreply, assign(socket, form: form, form_kind: :move)}
    end
  end

  # -- events: live and git --------------------------------------------------------------

  def handle_event("apply", _params, socket) do
    if socket.assigns.can_edit,
      do: {:noreply, socket |> apply_live() |> put_flash(:info, "Applied to the running zones")},
      else: {:noreply, socket}
  end

  def handle_event("commit_change", %{"message" => message}, socket),
    do: {:noreply, assign(socket, commit_message: message)}

  def handle_event("commit", %{"message" => message}, socket) do
    if socket.assigns.can_edit do
      case ContentGit.commit(socket.assigns.file, message) do
        {:ok, head} ->
          audit(socket, "content.commit", %{commit: head})

          {:noreply,
           socket
           |> assign(commit_message: "")
           |> load_git()
           |> load_diff()
           |> put_flash(:info, "Committed: #{head}")}

        {:error, reason} ->
          {:noreply, put_flash(socket, :error, "Not committed: #{git_error(reason)}")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("push", _params, socket) do
    if socket.assigns.can_edit do
      case ContentGit.push(socket.assigns.file) do
        {:ok, _} ->
          audit(socket, "content.push", %{
            branch: socket.assigns.git_info && socket.assigns.git_info.branch
          })

          {:noreply, put_flash(socket, :info, "Pushed")}

        {:error, reason} ->
          {:noreply, put_flash(socket, :error, "Not pushed: #{git_error(reason)}")}
      end
    else
      {:noreply, socket}
    end
  end

  # -- saving ----------------------------------------------------------------------------

  defp save(%{assigns: %{can_edit: false}} = socket, _list, _entry, _form),
    do: {:noreply, put_flash(socket, :error, "Editing is not available")}

  defp save(socket, _list, {:error, problems}, form),
    do: {:noreply, socket |> assign(form: form) |> put_flash(:error, problem_text(problems))}

  defp save(socket, list, {:ok, entry}, form) do
    doc = CustomSpawns.put(socket.assigns.doc, list, entry)

    case CustomSpawns.write(doc) do
      :ok ->
        audit(socket, "content.save", Map.take(entry, ["id", "world_id", "creature_id"]))

        {:noreply,
         socket
         |> assign(doc: doc, form: nil, form_kind: nil, creature_results: [])
         |> apply_live()
         |> load_git()
         |> put_flash(:info, saved_text(list, entry))}

      {:error, problems} ->
        {:noreply, socket |> assign(form: form) |> put_flash(:error, problem_text(problems))}
    end
  end

  defp saved_text("spawns", e),
    do: "Saved #{e["id"]}: #{ContentLookup.creature_name(e["creature_id"])} is in the world now"

  defp saved_text("moves", e),
    do:
      "Saved #{e["id"]}: #{ContentLookup.creature_name(e["creature_id"])} is changed in the world now"

  # What the picked unit has now, shown beside the edit's fields.
  defp current_values(unit) do
    yaw =
      case unit[:rotation] do
        [y, _, _] when is_number(y) -> "#{Float.round(y * 180 / :math.pi(), 1)}°"
        _ -> "0°"
      end

    "facing #{yaw}, level #{unit[:level] || "own"}, faction #{unit[:faction1] || "own"}, " <>
      "respawn #{if unit[:respawn_time_ms], do: "#{div(unit[:respawn_time_ms], 1000)} s", else: "own"}, " <>
      "look #{if unit[:display_info] in [nil, 0], do: "own", else: unit[:display_info]}"
  end

  defp apply_live(socket), do: assign(socket, last_apply: Portal.apply_custom_spawns(:all))

  defp load_diff(socket) do
    case ContentGit.diff(socket.assigns.file) do
      {:ok, diff} -> assign(socket, diff: diff)
      {:error, reason} -> assign(socket, diff: "(no diff: #{git_error(reason)})")
    end
  end

  defp audit(socket, action, details),
    do: Authorization.log_action(socket.assigns.current_account, action, "content", nil, details)

  defp problem_text(problems) when is_list(problems),
    do: "Not saved: " <> Enum.join(problems, "; ")

  defp problem_text(other), do: "Not saved: #{inspect(other)}"

  defp git_error(:nothing_to_commit), do: "nothing to commit"
  defp git_error(:empty_message), do: "the commit needs a message"
  defp git_error(:not_a_repository), do: "the server does not run from a git checkout"
  defp git_error(:git_missing), do: "git is not installed"
  defp git_error({:git, out}), do: out
  defp git_error(other), do: inspect(other)

  # -- form <-> entry --------------------------------------------------------------------

  defp spawn_form_params(e) do
    [x, y, z] = e["position"] || ["", "", ""]
    [yaw | _] = e["rotation"] || [0.0]

    %{
      "id" => e["id"],
      "world_id" => str(e["world_id"]),
      "creature_id" => str(e["creature_id"]),
      "creature_query" => "",
      "x" => str(x),
      "y" => str(y),
      "z" => str(z),
      "yaw" => str(Float.round(yaw * 180 / :math.pi(), 1)),
      "level" => str(e["level"]),
      "faction" => str(e["faction1"]),
      "respawn_s" => str(div(e["respawn_time_ms"] || 0, 1000)),
      "entity_type" => str(e["entity_type"] || CustomSpawns.default_entity_type()),
      "provenance" => e["provenance"] || "guess",
      "basis" => e["basis"] || ""
    }
  end

  defp blank_move(world) do
    %{
      "id" => "",
      "world_id" => world,
      "creature_id" => "",
      "from_x" => "",
      "from_y" => "",
      "from_z" => "",
      "to_x" => "",
      "to_y" => "",
      "to_z" => "",
      "retire" => "false",
      "yaw" => "",
      "level" => "",
      "faction" => "",
      "respawn_s" => "",
      "display_info" => "",
      "current" => nil,
      "provenance" => "guess",
      "basis" => ""
    }
  end

  defp move_form_params(e) do
    [fx, fy, fz] = e["from"] || ["", "", ""]
    [tx, ty, tz] = e["to"] || ["", "", ""]

    %{
      "id" => e["id"],
      "world_id" => str(e["world_id"]),
      "creature_id" => str(e["creature_id"]),
      "from_x" => str(fx),
      "from_y" => str(fy),
      "from_z" => str(fz),
      "to_x" => str(tx),
      "to_y" => str(ty),
      "to_z" => str(tz),
      "retire" => to_string(e["retire"] == true),
      "yaw" =>
        case e["rotation"] do
          [y | _] -> str(Float.round(y * 180 / :math.pi(), 1))
          _ -> ""
        end,
      "level" => str(e["level"]),
      "faction" => str(e["faction1"]),
      "respawn_s" => if(e["respawn_time_ms"], do: str(div(e["respawn_time_ms"], 1000)), else: ""),
      "display_info" => str(e["display_info"]),
      "current" => nil,
      "provenance" => e["provenance"] || "guess",
      "basis" => e["basis"] || ""
    }
  end

  defp spawn_entry(f, doc) do
    faction = int(f["faction"])
    yaw = (num(f["yaw"]) || 0.0) * :math.pi() / 180

    entry = %{
      "id" => if(blank?(f["id"]), do: CustomSpawns.new_id(doc, :spawn), else: f["id"]),
      "world_id" => int(f["world_id"]),
      "creature_id" => int(f["creature_id"]),
      "entity_type" => int(f["entity_type"]) || CustomSpawns.default_entity_type(),
      "position" => vector([f["x"], f["y"], f["z"]]),
      "rotation" => [Float.round(yaw, 6), 0.0, 0.0],
      "level" => int(f["level"]),
      "faction1" => faction,
      "faction2" => faction,
      "respawn_time_ms" => (int(f["respawn_s"]) || 0) * 1000,
      "provenance" => f["provenance"],
      "basis" => String.trim(f["basis"] || "")
    }

    checked(entry, CustomSpawns.spawn_problems(entry))
  end

  defp move_entry(f, doc) do
    retire = f["retire"] == "true"

    entry = %{
      "id" => if(blank?(f["id"]), do: CustomSpawns.new_id(doc, :move), else: f["id"]),
      "world_id" => int(f["world_id"]),
      "creature_id" => int(f["creature_id"]),
      "from" => vector([f["from_x"], f["from_y"], f["from_z"]]),
      "to" => if(retire, do: nil, else: vector([f["to_x"], f["to_y"], f["to_z"]])),
      "retire" => if(retire, do: true, else: nil),
      "rotation" =>
        if(not retire and num(f["yaw"]),
          do: [Float.round(num(f["yaw"]) * :math.pi() / 180, 6), 0.0, 0.0]
        ),
      "level" => if(not retire, do: int(f["level"])),
      "faction1" => if(not retire, do: int(f["faction"])),
      "faction2" => if(not retire, do: int(f["faction"])),
      "respawn_time_ms" => if(not retire and int(f["respawn_s"]), do: int(f["respawn_s"]) * 1000),
      "display_info" => if(not retire, do: int(f["display_info"])),
      "provenance" => f["provenance"],
      "basis" => String.trim(f["basis"] || "")
    }

    checked(entry, CustomSpawns.move_problems(entry))
  end

  defp checked(entry, []),
    do: {:ok, entry |> Enum.reject(fn {_k, v} -> is_nil(v) end) |> Map.new()}

  defp checked(_entry, problems), do: {:error, problems}

  defp vector(parts) do
    case Enum.map(parts, &num/1) do
      [x, y, z] when is_float(x) and is_float(y) and is_float(z) ->
        CustomSpawns.round_vector([x, y, z])

      _ ->
        nil
    end
  end

  defp int(s) when is_binary(s) do
    case Integer.parse(String.trim(s)) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp int(n) when is_integer(n), do: n
  defp int(_), do: nil

  defp num(s) when is_binary(s) do
    case Float.parse(String.trim(s)) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp num(n) when is_number(n), do: n * 1.0
  defp num(_), do: nil

  defp blank?(s), do: s in [nil, ""]

  defp str(nil), do: ""
  defp str(v), do: to_string(v)

  # -- view helpers ----------------------------------------------------------------------

  defp shown(entries, ""), do: entries
  defp shown(entries, world), do: Enum.filter(entries, &(to_string(&1["world_id"]) == world))

  defp at([x, y, z]), do: "#{round(x)} #{round(y)} #{round(z)}"
  defp at(_), do: ""

  defp goto([x, y, z], world),
    do: "/c teleport coordinates #{round(x)} #{round(y + 1)} #{round(z)} #{world}"

  defp goto(_, _), do: ""

  defp status_badge(:clean), do: {"badge-success", "committed"}
  defp status_badge(:modified), do: {"badge-warning", "uncommitted changes"}
  defp status_badge(:untracked), do: {"badge-warning", "new file, not committed"}
  defp status_badge({:error, reason}), do: {"badge-ghost", git_error(reason)}

  defp apply_summary(nil), do: nil
  defp apply_summary([]), do: "No running zone needed a change."

  defp apply_summary(results) do
    Enum.map_join(results, ", ", fn r ->
      "world #{r.zone_id}/#{r.instance_id}: +#{r.added} -#{r.removed} ~#{Map.get(r, :changed, 0)}" <>
        if(r.failed > 0, do: " (#{r.failed} failed)", else: "")
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold">Content: Spawns</h1>
          <p class="text-base-content/70">
            The server's own spawns and moves, in <code class="text-xs">{@file}</code>.
          </p>
        </div>
        <div class="flex items-center gap-2">
          <span class={["badge", elem(status_badge(@git_status), 0)]}>
            {elem(status_badge(@git_status), 1)}
          </span>
          <span :if={@git_info} class="text-sm text-base-content/60">
            {@git_info.branch} · {@git_info.head}
          </span>
          <button :if={@can_edit} class="btn btn-sm" phx-click="apply">Apply to running zones</button>
        </div>
      </div>

      <div :if={not @enabled} class="alert alert-info">
        The editor is read-only here. It writes files and commits only where the server runs from a
        git checkout with <code>config :bezgelor_portal, content_editor: true</code>
        (set in config/dev.exs).
      </div>
      <div :if={@read_error} class="alert alert-error">The file could not be read: {@read_error}</div>
      <div :if={@last_apply} class="text-sm text-base-content/70">
        Last apply: {apply_summary(@last_apply)}
      </div>

      <div role="tablist" class="tabs tabs-bordered">
        <a
          :for={t <- @tabs}
          role="tab"
          class={["tab", @tab == t && "tab-active"]}
          phx-click="tab"
          phx-value-tab={t}
        >
          {tab_label(t)}
          <span :if={t == :spawns} class="badge badge-sm ml-1">{length(@doc["spawns"])}</span>
          <span :if={t == :moves} class="badge badge-sm ml-1">{length(@doc["moves"])}</span>
        </a>
      </div>

      <div :if={@tab in [:spawns, :moves]} class="space-y-4">
        <div class="flex flex-wrap items-center gap-3">
          <form phx-change="filter">
            <input
              type="text"
              name="world"
              value={@world_filter}
              placeholder="World id"
              class="input input-bordered input-sm w-32"
            />
          </form>
          <button
            :if={@can_edit and @tab == :spawns}
            class="btn btn-sm btn-primary"
            phx-click="new_spawn"
          >
            New spawn
          </button>
          <button
            :if={@can_edit and @tab == :moves}
            class="btn btn-sm btn-primary"
            phx-click="new_move"
          >
            Change an NPC
          </button>
          <span class="text-sm text-base-content/60">
            In the game: <span :if={@characters == []}>none of your characters</span>
            <span :for={c <- @characters} class="badge badge-sm">
              {c.character_name} (world {c.zone_id})
            </span>
            <button class="btn btn-xs btn-ghost" phx-click="refresh_characters">
              <.icon name="hero-arrow-path" class="size-3" />
            </button>
          </span>
        </div>

        <.spawn_form
          :if={@form_kind == :spawn}
          form={@form}
          characters={@characters}
          creature_results={@creature_results}
          can_edit={@can_edit}
        />
        <.move_form
          :if={@form_kind == :move}
          form={@form}
          characters={@characters}
          can_edit={@can_edit}
        />

        <div :if={@tab == :moves and @can_edit and @form_kind == nil} class="card bg-base-100 shadow">
          <div class="card-body space-y-2">
            <h2 class="card-title text-base">Units near your character</h2>
            <p class="text-sm text-base-content/70">
              Lists the units within {near_radius()} m of where your character stands. Pick one to
              change it, move it to where you stand, or remove it.
            </p>
            <div class="flex gap-2">
              <button
                :for={c <- @characters}
                class="btn btn-sm"
                phx-click="nearby"
                phx-value-character_id={c.character_id}
              >
                Near {c.character_name}
              </button>
            </div>
            <table :if={@nearby != []} class="table table-sm">
              <thead>
                <tr>
                  <th>Creature</th>
                  <th>At</th>
                  <th>Distance</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={{u, i} <- Enum.with_index(@nearby)}>
                  <td>
                    {ContentLookup.creature_name(u.creature_id)}
                    <span class="text-xs text-base-content/50">{u.creature_id}</span>
                    <span :if={u.designed} class="badge badge-xs">designed</span>
                    <span :if={u.custom_edit} class="badge badge-xs badge-info">edited</span>
                  </td>
                  <td>{at(u.position)}</td>
                  <td>{Float.round(u.distance, 1)} m</td>
                  <td class="space-x-1">
                    <button
                      class="btn btn-xs"
                      phx-click="move_nearby"
                      phx-value-index={i}
                      phx-value-how="edit"
                    >
                      Change
                    </button>
                    <button
                      :if={is_nil(u.custom_edit)}
                      class="btn btn-xs"
                      phx-click="move_nearby"
                      phx-value-index={i}
                      phx-value-how="here"
                    >
                      Move here
                    </button>
                    <button
                      :if={is_nil(u.custom_edit)}
                      class="btn btn-xs"
                      phx-click="move_nearby"
                      phx-value-index={i}
                      phx-value-how="remove"
                    >
                      Remove
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div class="card bg-base-100 shadow">
          <div class="card-body overflow-x-auto">
            <table :if={@tab == :spawns} id="custom-spawns" class="table table-sm">
              <thead>
                <tr>
                  <th>Creature</th>
                  <th>World</th>
                  <th>At</th>
                  <th>Level</th>
                  <th>Respawn</th>
                  <th>Basis</th>
                  <th>GM</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={e <- shown(@doc["spawns"], @world_filter)}>
                  <td>
                    <div class="font-medium">{ContentLookup.creature_name(e["creature_id"])}</div>
                    <div class="text-xs text-base-content/50">{e["creature_id"]} · {e["id"]}</div>
                  </td>
                  <td>{e["world_id"]}</td>
                  <td>{at(e["position"])}</td>
                  <td>{e["level"] || "own"}</td>
                  <td>
                    {if (e["respawn_time_ms"] || 0) > 0,
                      do: "#{div(e["respawn_time_ms"], 1000)} s",
                      else: "never"}
                  </td>
                  <td class="max-w-xs">
                    <span class={["badge badge-sm", e["provenance"] == "guess" && "badge-warning"]}>
                      {e["provenance"]}
                    </span>
                    <span class="text-xs">{e["basis"]}</span>
                  </td>
                  <td><code class="text-xs">{goto(e["position"], e["world_id"])}</code></td>
                  <td class="space-x-1 whitespace-nowrap">
                    <button :if={@can_edit} class="btn btn-xs" phx-click="edit" phx-value-id={e["id"]}>
                      Edit
                    </button>
                    <button
                      :if={@can_edit}
                      class="btn btn-xs btn-error btn-outline"
                      phx-click="delete"
                      phx-value-id={e["id"]}
                      data-confirm="Delete this spawn?"
                    >
                      Delete
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
            <p
              :if={@tab == :spawns and shown(@doc["spawns"], @world_filter) == []}
              class="text-base-content/50"
            >
              No spawns of your own yet.
            </p>

            <table :if={@tab == :moves} id="custom-moves" class="table table-sm">
              <thead>
                <tr>
                  <th>Creature</th>
                  <th>World</th>
                  <th>At</th>
                  <th>Change</th>
                  <th>Basis</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={e <- shown(@doc["moves"], @world_filter)}>
                  <td>
                    <div class="font-medium">{ContentLookup.creature_name(e["creature_id"])}</div>
                    <div class="text-xs text-base-content/50">{e["creature_id"]} · {e["id"]}</div>
                  </td>
                  <td>{e["world_id"]}</td>
                  <td>{at(e["from"])}</td>
                  <td>{edit_summary(e)}</td>
                  <td class="max-w-xs">
                    <span class={["badge badge-sm", e["provenance"] == "guess" && "badge-warning"]}>
                      {e["provenance"]}
                    </span>
                    <span class="text-xs">{e["basis"]}</span>
                  </td>
                  <td class="space-x-1 whitespace-nowrap">
                    <button :if={@can_edit} class="btn btn-xs" phx-click="edit" phx-value-id={e["id"]}>
                      Edit
                    </button>
                    <button
                      :if={@can_edit}
                      class="btn btn-xs btn-error btn-outline"
                      phx-click="delete"
                      phx-value-id={e["id"]}
                      data-confirm="Delete this move?"
                    >
                      Delete
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
            <p
              :if={@tab == :moves and shown(@doc["moves"], @world_filter) == []}
              class="text-base-content/50"
            >
              No edits of existing NPCs yet.
            </p>
          </div>
        </div>
      </div>

      <div :if={@tab == :changes} class="space-y-4">
        <div class="card bg-base-100 shadow">
          <div class="card-body space-y-3">
            <h2 class="card-title text-base">Uncommitted changes</h2>
            <pre class="bg-base-200 rounded p-3 text-xs overflow-x-auto max-h-[32rem]"><div :for={line <- String.split(@diff || "", "\n")} class={diff_class(line)}>{line}</div></pre>
            <p :if={@diff in [nil, ""]} class="text-base-content/50">Nothing to commit.</p>
            <form
              :if={@can_edit}
              phx-submit="commit"
              phx-change="commit_change"
              class="flex flex-wrap gap-2"
            >
              <input
                type="text"
                name="message"
                value={@commit_message}
                placeholder="Commit message, e.g. Add a vendor to Thayd"
                class="input input-bordered input-sm flex-1 min-w-80"
              />
              <button class="btn btn-sm btn-primary" disabled={@diff in [nil, ""]}>Commit</button>
              <button type="button" class="btn btn-sm" phx-click="push">Push</button>
            </form>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp near_radius, do: round(@near_radius)

  defp tab_label(:spawns), do: "Spawns"
  defp tab_label(:moves), do: "Existing NPCs"
  defp tab_label(:changes), do: "Changes"

  defp edit_summary(%{"retire" => true}), do: "removed"

  defp edit_summary(e) do
    [
      e["to"] && "to #{at(e["to"])}",
      e["rotation"] && "facing #{Float.round(hd(e["rotation"]) * 180 / :math.pi(), 1)}°",
      e["level"] && "level #{e["level"]}",
      e["faction1"] && "faction #{e["faction1"]}",
      e["respawn_time_ms"] && "respawn #{div(e["respawn_time_ms"], 1000)} s",
      e["display_info"] && "look #{e["display_info"]}"
    ]
    |> Enum.reject(&(&1 in [nil, false]))
    |> Enum.join(", ")
  end

  defp diff_class("+" <> _), do: "text-success"
  defp diff_class("-" <> _), do: "text-error"
  defp diff_class("@@" <> _), do: "text-info"
  defp diff_class(_), do: nil

  attr :form, :map, required: true
  attr :characters, :list, required: true
  attr :creature_results, :list, required: true
  attr :can_edit, :boolean, required: true

  defp spawn_form(assigns) do
    ~H"""
    <div class="card bg-base-100 shadow">
      <form class="card-body space-y-3" phx-change="form_change" phx-submit="save">
        <h2 class="card-title text-base">
          {if @form["id"] in [nil, ""], do: "New spawn", else: "Spawn #{@form["id"]}"}
        </h2>

        <div class="grid gap-3 md:grid-cols-2">
          <label class="form-control">
            <span class="label-text">Creature: search by name or id</span>
            <input
              type="text"
              name="entry[creature_query]"
              value={@form["creature_query"]}
              class="input input-bordered input-sm"
              phx-debounce="300"
              autocomplete="off"
            />
            <ul
              :if={@creature_results != []}
              class="menu menu-sm bg-base-200 rounded mt-1 max-h-60 overflow-y-auto"
            >
              <li :for={c <- @creature_results}>
                <a phx-click="pick_creature" phx-value-id={c.id}>
                  {c.name} <span class="text-xs opacity-60">{c.id}</span>
                </a>
              </li>
            </ul>
          </label>
          <label class="form-control">
            <span class="label-text">Creature id</span>
            <input
              type="text"
              name="entry[creature_id]"
              value={@form["creature_id"]}
              class="input input-bordered input-sm"
            />
            <span :if={@form["creature_id"] not in [nil, ""]} class="text-xs text-base-content/60">
              {ContentLookup.creature_name(int_or_nil(@form["creature_id"]))}
            </span>
          </label>
        </div>

        <div class="flex flex-wrap items-end gap-3">
          <label class="form-control w-28">
            <span class="label-text">World</span>
            <input
              type="text"
              name="entry[world_id]"
              value={@form["world_id"]}
              class="input input-bordered input-sm"
            />
          </label>
          <label :for={k <- ~w(x y z)} class="form-control w-32">
            <span class="label-text">{String.upcase(k)}</span>
            <input
              type="text"
              name={"entry[#{k}]"}
              value={@form[k]}
              class="input input-bordered input-sm"
            />
          </label>
          <label class="form-control w-28">
            <span class="label-text">Facing (°)</span>
            <input
              type="text"
              name="entry[yaw]"
              value={@form["yaw"]}
              class="input input-bordered input-sm"
            />
          </label>
          <button
            :for={c <- @characters}
            type="button"
            class="btn btn-sm"
            phx-click="use_location"
            phx-value-character_id={c.character_id}
          >
            <.icon name="hero-map-pin" class="size-4" /> Where {c.character_name} stands
          </button>
        </div>

        <div class="flex flex-wrap items-end gap-3">
          <label class="form-control w-28">
            <span class="label-text">Level</span>
            <input
              type="text"
              name="entry[level]"
              value={@form["level"]}
              placeholder="own"
              class="input input-bordered input-sm"
            />
          </label>
          <label class="form-control w-28">
            <span class="label-text">Faction</span>
            <input
              type="text"
              name="entry[faction]"
              value={@form["faction"]}
              placeholder="own"
              class="input input-bordered input-sm"
            />
          </label>
          <label class="form-control w-32">
            <span class="label-text">Respawn (s, 0 never)</span>
            <input
              type="text"
              name="entry[respawn_s]"
              value={@form["respawn_s"]}
              class="input input-bordered input-sm"
            />
          </label>
          <label class="form-control w-28">
            <span class="label-text">Entity type</span>
            <input
              type="text"
              name="entry[entity_type]"
              value={@form["entity_type"]}
              class="input input-bordered input-sm"
            />
          </label>
        </div>

        <.provenance_fields form={@form} />

        <div class="flex gap-2">
          <button :if={@can_edit} class="btn btn-sm btn-primary">Save and spawn</button>
          <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel">Cancel</button>
        </div>
      </form>
    </div>
    """
  end

  attr :form, :map, required: true
  attr :characters, :list, required: true
  attr :can_edit, :boolean, required: true

  defp move_form(assigns) do
    ~H"""
    <div class="card bg-base-100 shadow">
      <form class="card-body space-y-3" phx-change="form_change" phx-submit="save">
        <h2 class="card-title text-base">
          {if @form["id"] in [nil, ""], do: "Change an NPC", else: "Edit #{@form["id"]}"}
          <span
            :if={@form["creature_id"] not in [nil, ""]}
            class="text-sm font-normal text-base-content/60"
          >
            {ContentLookup.creature_name(int_or_nil(@form["creature_id"]))}
          </span>
        </h2>
        <div class="flex flex-wrap items-end gap-3">
          <label class="form-control w-28">
            <span class="label-text">World</span>
            <input
              type="text"
              name="entry[world_id]"
              value={@form["world_id"]}
              class="input input-bordered input-sm"
            />
          </label>
          <label class="form-control w-32">
            <span class="label-text">Creature id</span>
            <input
              type="text"
              name="entry[creature_id]"
              value={@form["creature_id"]}
              class="input input-bordered input-sm"
            />
          </label>
        </div>
        <div class="flex flex-wrap items-end gap-3">
          <span class="label-text w-12">From</span>
          <input
            :for={k <- ~w(from_x from_y from_z)}
            type="text"
            name={"entry[#{k}]"}
            value={@form[k]}
            class="input input-bordered input-sm w-32"
          />
        </div>
        <label class="label cursor-pointer justify-start gap-2">
          <input type="hidden" name="entry[retire]" value="false" />
          <input
            type="checkbox"
            name="entry[retire]"
            value="true"
            checked={@form["retire"] == "true"}
            class="checkbox checkbox-sm"
          />
          <span class="label-text">Remove the unit</span>
        </label>
        <p :if={@form["current"] && @form["retire"] != "true"} class="text-sm text-base-content/60">
          Now: {@form["current"]}. Leave a field empty to keep it.
        </p>
        <div :if={@form["retire"] != "true"} class="flex flex-wrap items-end gap-3">
          <label
            :for={
              {k, label} <- [
                {"yaw", "Facing (°)"},
                {"level", "Level"},
                {"faction", "Faction"},
                {"respawn_s", "Respawn (s)"},
                {"display_info", "Look (display info)"}
              ]
            }
            class="form-control w-32"
          >
            <span class="label-text">{label}</span>
            <input
              type="text"
              name={"entry[#{k}]"}
              value={@form[k]}
              class="input input-bordered input-sm"
            />
          </label>
        </div>
        <div :if={@form["retire"] != "true"} class="flex flex-wrap items-end gap-3">
          <span class="label-text w-24">New position</span>
          <input
            :for={k <- ~w(to_x to_y to_z)}
            type="text"
            name={"entry[#{k}]"}
            value={@form[k]}
            class="input input-bordered input-sm w-32"
          />
          <button
            :for={c <- @characters}
            type="button"
            class="btn btn-sm"
            phx-click="use_location"
            phx-value-character_id={c.character_id}
          >
            <.icon name="hero-map-pin" class="size-4" /> Where {c.character_name} stands
          </button>
        </div>

        <.provenance_fields form={@form} />

        <div class="flex gap-2">
          <button :if={@can_edit} class="btn btn-sm btn-primary">Save</button>
          <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel">Cancel</button>
        </div>
      </form>
    </div>
    """
  end

  attr :form, :map, required: true

  defp provenance_fields(assigns) do
    ~H"""
    <div class="grid gap-3 md:grid-cols-[10rem_1fr]">
      <label class="form-control">
        <span class="label-text">Provenance</span>
        <select name="entry[provenance]" class="select select-bordered select-sm">
          <option :for={c <- CustomSpawns.classes()} value={c} selected={@form["provenance"] == c}>
            {c}
          </option>
        </select>
      </label>
      <label class="form-control">
        <span class="label-text">Basis: why it is here (a source, a screenshot, your reason)</span>
        <input
          type="text"
          name="entry[basis]"
          value={@form["basis"]}
          class="input input-bordered input-sm"
        />
      </label>
    </div>
    """
  end

  defp int_or_nil(s) do
    case Integer.parse(to_string(s)) do
      {n, ""} -> n
      _ -> nil
    end
  end
end
