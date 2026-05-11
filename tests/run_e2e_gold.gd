extends Node

# E2E smoke for the gold display chain. Boots the real Main scene and
# verifies that crediting Stats.gold renders into the CharacterSheet
# overlay's gold row via the signal chain.
#
# Bulk-sell trigger surfaces (G hotkey, HUD SellBtn) were removed pending
# a per-slot sell redesign; the only remaining gold surface is the live
# display, so this e2e tests the display chain end-to-end. Sister to
# run_e2e_forge.gd.
#
# Run via ./run-e2e.sh. Exits 0 on pass, 1 on fail.

const MainScene = preload("res://scenes/Main.tscn")

var failures: Array[String] = []


func _ready() -> void:
	print("=" .repeat(50))
	print("e2e: gold credit → character sheet display")
	print("=" .repeat(50))
	call_deferred("_run")


func _run() -> void:
	var main := MainScene.instantiate()
	add_child(main)

	# Drain deferred wiring: CharacterSheet seeds its handlers in _ready,
	# and the gold-changed signal binding needs the autoload-emit to settle.
	await get_tree().process_frame
	await get_tree().process_frame

	var hud: CanvasLayer = get_tree().get_first_node_in_group("hud")
	if hud == null: _fail("no hud in scene")
	if not failures.is_empty():
		_finish(main)
		return

	var sheet: Control = hud.get_node_or_null("CharacterSheet")
	var gold_label: Label = null
	if sheet != null:
		gold_label = sheet.get_node_or_null("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value")
	if sheet == null: _fail("hud has no CharacterSheet child")
	if gold_label == null: _fail("character sheet has no gold value label")
	if not failures.is_empty():
		_finish(main)
		return

	# Baseline: fresh scene → Stats.gold=0, sheet seeded "0g" via the handler.
	if Stats.gold != 0:
		_fail("baseline Stats.gold expected 0, got %d" % Stats.gold)
	if gold_label.text != "0g":
		_fail("baseline gold label expected '0g', got '%s'" % gold_label.text)

	# Credit gold directly; the chain Stats.gold_changed →
	# CharacterSheet._on_gold_changed → label.text must light up.
	Stats.earn_gold(42)
	await get_tree().process_frame
	if Stats.gold != 42:
		_fail("after earn_gold(42): expected Stats.gold=42, got %d" % Stats.gold)
	if gold_label.text != "42g":
		_fail("after earn_gold(42): gold label expected '42g', got '%s'" % gold_label.text)

	# Spend half, confirm label tracks the decrement too.
	Stats.try_spend_gold(20)
	await get_tree().process_frame
	if Stats.gold != 22:
		_fail("after try_spend_gold(20): expected Stats.gold=22, got %d" % Stats.gold)
	if gold_label.text != "22g":
		_fail("after try_spend_gold(20): gold label expected '22g', got '%s'" % gold_label.text)

	# Sheet visibility toggle exercises the HUD → CharacterSheet path
	# while the gold row is non-stub.
	var pre_toggle := sheet.visible
	hud._on_action("char")
	var after_open := sheet.visible
	hud._on_action("char")
	var after_close := sheet.visible
	if pre_toggle != false: _fail("sheet should start hidden, was visible")
	if after_open != true: _fail("_on_action('char') did not open sheet")
	if after_close != false: _fail("_on_action('char') did not close sheet on second call")

	_finish(main)


func _fail(msg: String) -> void:
	failures.append(msg)
	print("  ✗ %s" % msg)


func _finish(main: Node) -> void:
	main.queue_free()
	print()
	print("=" .repeat(50))
	if failures.is_empty():
		print("e2e: PASS")
		print("=" .repeat(50))
		get_tree().quit(0)
	else:
		print("e2e: FAIL — %d issue(s)" % failures.size())
		for f in failures:
			print("  - %s" % f)
		print("=" .repeat(50))
		get_tree().quit(1)
