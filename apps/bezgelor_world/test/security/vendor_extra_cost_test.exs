defmodule BezgelorWorld.Security.VendorExtraCostTest do
  @moduledoc """
  Sicherheits-Nachweis (Befund 7 der Analyse "Was glaubt der Server dem Client?").

  Hat ein Haendler-Item Zusatzkosten in einer anderen Waehrung oder einem Item
  (ItemExtraCost), rechnet `BezgelorWorld.Vendor` diese Kosten NICHT mit der
  gekauften Menge hoch (`vendor.ex`, Zweig "Extra costs are charged as listed").
  Die Menge (`vendor_item_qty`) kommt als uint32 vom Client. Fuer 10 Stueck zahlt
  man also nur die Zusatzkosten fuer 1 Stueck.

  Hinweis: In den aktuellen Daten (`entity_vendors.json`) hat KEIN Haendler solche
  Zusatzkosten, die Luecke ist also derzeit ruhend. Dieser Test baut die Situation
  darum selbst nach (eine Haendler-Sitzung mit einem Item, dessen `extra_cost1`
  eine Waehrung verlangt), um zu zeigen, wie der Server rechnet, sobald du solche
  Haendler eintraegst (z. B. mit dem Content-Editor).

  Ausnutzbar per Archiv? Ja, sobald es einen solchen Haendler gibt: der Client
  schickt nur Listenposition und Menge; den Preis bestimmt der Server, und er
  multipliziert die Zusatzkosten nicht.

  Erwartung nach einem Fix (`c.quantity * qty`): fuer qty 10 werden 50 statt 5
  verlangt; dann ist die Assertion umzudrehen.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.{Inventory, Vendor}
  alias BezgelorData.Store

  # ItemExtraCostType: 2 = Waehrung.
  @extra_currency 2
  @currency_id 9

  defp some_item_id do
    case Store.list(:items) do
      [row | _] -> row.id
      _ -> nil
    end
  end

  defp vendor_with_extra_cost(item_id) do
    %{
      categories: [],
      items: [
        %{
          index: 0,
          item_id: item_id,
          category_index: 0,
          extra_cost1: %{type: @extra_currency, item_or_currency_id: @currency_id, quantity: 5},
          extra_cost2: %{type: 0, item_or_currency_id: 0, quantity: 0}
        }
      ],
      sell_price_multiplier: 1.0,
      buy_price_multiplier: 1.0
    }
  end

  setup do
    on_exit(fn -> Vendor.restore_session(%{vendor: nil, buyback: [], next_id: 1}) end)
    :ok
  end

  test "Zusatzkosten werden nicht mit der Menge multipliziert" do
    item_id = some_item_id()

    if item_id == nil do
      assert true
    else
      Vendor.restore_session(%{
        vendor: vendor_with_extra_cost(item_id),
        buyback: [],
        next_id: 1,
        unit: 1
      })

      # Genug Waehrung im Beutel, damit die Bezahlbarkeits-Pruefung nicht vorher stoppt.
      money = %{@currency_id => 1_000}
      empty = Inventory.new(1, [])

      # Kauf von 10 Stueck.
      assert {:ok, _model, deltas, []} = Vendor.purchase(empty, money, 0, 10)

      # LUECKE: nur 5 abgebucht (1x), nicht 50 (10x). Nach einem Fix muss hier -50 stehen.
      assert {@currency_id, charged} = Enum.find(deltas, fn {id, _} -> id == @currency_id end)

      assert charged == -5,
             "Luecke geschlossen? Dann wurde #{charged} statt -5 abgebucht und der Test ist anzupassen."
    end
  end
end
