using Godot;
using Godot.Collections;
using System.Collections.Generic;

public partial class InventoryService : Node
{
    [Signal] public delegate void InventoryChangedEventHandler();
    [Signal] public delegate void ActiveEffectsChangedEventHandler();
    // Fired when a utility item with kind == "save_now" is activated.
    // GameLoop listens and writes a journey save in response. Separate signal
    // from ActiveEffectsChanged because save_now never enters _active.
    [Signal] public delegate void SaveRequestedEventHandler();
    // Fired when a utility item with kind == "skip_round" is activated. Same shape as
    // SaveRequested: instantaneous, never enters _active.
    [Signal] public delegate void SkipRoundRequestedEventHandler();
    // Fired when an override item (category == "override") is activated. GameLoop's takeover
    // coordinator loads the item's funscript bundle and plays it over the round. Like save_now/
    // skip_round it's instantaneous here (consumed, never enters _active).
    [Signal] public delegate void OverrideActivatedEventHandler(string itemId);

    // Fired for EVERY successful activation, whatever kind the item turns out to be. The boss
    // encounter's conditions count item use, and a consumer counting it must not have to know which of
    // ActivateItem's several early-returning branches a given kind exits through.
    [Signal] public delegate void ItemActivatedEventHandler(string itemId, string itemKind);

    // Fired alongside ItemActivated with the parts of a use that happen AT ONCE rather than over a
    // duration: points to award, and a sound to play instead of the default click. Kept separate from
    // ItemActivated so the instantaneous side can grow without changing that signal's shape, and sent
    // as a dictionary rather than three arguments for the same reason.
    //
    // Keys: id, score_add (int), sound (String), sound_volume (float).
    [Signal] public delegate void ItemUsedEventHandler(Godot.Collections.Dictionary use);

    // Fired when an activation was refused for a reason worth explaining, so the UI can say why rather
    // than appearing to ignore the click.
    [Signal] public delegate void ItemRefusedEventHandler(string reason);

    // ---------------------------------------------------------------------------
    // Item registry
    // Loaded from res://data/shop_items.json on startup. Edit that file to tune
    // balance without touching C#. Falls back to hardcoded defaults if the file
    // is missing or malformed.
    // ---------------------------------------------------------------------------

    // Non-static so it is populated once the node is ready (autoload order is safe).
    private Dictionary _registry = new Dictionary();

    // Author-defined, JOURNEY-scoped items — loaded from the journey's Items block each run
    // (LoadJourneyItems) and merged into lookups alongside the built-in _registry. A journey item
    // carries an "effects" bundle (a list of tuned effect dicts) instead of a single kind. Cleared
    // and repopulated per journey load, so stale items from a prior journey never leak.
    private Dictionary _journeyItems = new Dictionary();

    // Path of the JSON data file inside the project.
    private const string RegistryPath = "res://data/shop_items.json";

    public override void _Ready()
    {
        _LoadRegistry();
    }

    private void _LoadRegistry()
    {
        _registry.Clear();

        if (FileAccess.FileExists(RegistryPath))
        {
            using var registryFile = FileAccess.Open(RegistryPath, FileAccess.ModeFlags.Read);
            if (registryFile != null)
            {
                var json = new Json();
                if (json.Parse(registryFile.GetAsText()) == Error.Ok && json.Data.VariantType == Variant.Type.Array)
                {
                    foreach (var item in json.Data.AsGodotArray())
                    {
                        if (item.VariantType != Variant.Type.Dictionary)
                            continue;
                        var d = item.AsGodotDictionary();
                        var id = d.ContainsKey("id") ? d["id"].AsString() : "";
                        if (id != "")
                            _registry[id] = d;
                    }

                    GD.Print($"InventoryService: loaded {_registry.Count} items from {RegistryPath}");
                    return;
                }

                GD.PrintErr($"InventoryService: failed to parse {RegistryPath} — using hardcoded defaults.");
            }
        }
        else
        {
            GD.PrintErr($"InventoryService: {RegistryPath} not found — using hardcoded defaults.");
        }

        _LoadHardcodedDefaults();
    }

    private void _LoadHardcodedDefaults()
    {
        _registry["long_game"] = new Dictionary
        {
            ["id"] = "long_game",
            ["name"] = "The Long Game",
            ["description"] = "Expands the funscript stroke length by 20%.",
            ["category"] = "modifier",
            ["price"] = 30,
            ["duration_ms"] = 30000,
            ["kind"] = "scale",
            ["factor"] = 1.2f,
        };
        _registry["cock_lock"] = new Dictionary
        {
            ["id"] = "cock_lock",
            ["name"] = "Cock Lock",
            ["description"] = "Ignores funscript playback for 10 seconds.",
            ["category"] = "modifier",
            ["price"] = 25,
            ["duration_ms"] = 10000,
            ["kind"] = "block",
        };
        _registry["shrink_ray"] = new Dictionary
        {
            ["id"] = "shrink_ray",
            ["name"] = "Shrink Ray",
            ["description"] = "Reduces the funscript stroke length by 20%.",
            ["category"] = "modifier",
            ["price"] = 40,
            ["duration_ms"] = 30000,
            ["kind"] = "scale",
            ["factor"] = 0.8f,
        };
        _registry["final_inch"] = new Dictionary
        {
            ["id"] = "final_inch",
            ["name"] = "The Final Inch",
            ["description"] = "Confines the script to only the top 50% of the stroke range.",
            ["category"] = "modifier",
            ["price"] = 35,
            ["duration_ms"] = 25000,
            ["kind"] = "clamp",
            ["min"] = 50,
            ["max"] = 100,
        };
        _registry["low_tide"] = new Dictionary
        {
            ["id"] = "low_tide",
            ["name"] = "Low Tide",
            ["description"] = "Confines the script to only the bottom 50% of the stroke range.",
            ["category"] = "modifier",
            ["price"] = 35,
            ["duration_ms"] = 25000,
            ["kind"] = "clamp",
            ["min"] = 0,
            ["max"] = 50,
        };
        _registry["mirror"] = new Dictionary
        {
            ["id"] = "mirror",
            ["name"] = "Mirror",
            ["description"] = "Inverts all stroke positions for 30 seconds. Up becomes down.",
            ["category"] = "modifier",
            ["price"] = 30,
            ["duration_ms"] = 30000,
            ["kind"] = "reverse",
        };
        _registry["blackout"] = new Dictionary
        {
            ["id"] = "blackout",
            ["name"] = "Blackout",
            ["description"] = "Hides the video for 30 seconds. The device keeps going in the dark.",
            ["category"] = "modifier",
            ["price"] = 20,
            ["duration_ms"] = 30000,
            ["kind"] = "blackout",
        };
        _registry["score_rush"] = new Dictionary
        {
            ["id"] = "score_rush",
            ["name"] = "Score Rush",
            ["description"] = "Doubles score earned from every stroke for 30 seconds.",
            ["category"] = "modifier",
            ["price"] = 40,
            ["duration_ms"] = 30000,
            ["kind"] = "score_multiplier",
            ["factor"] = 2.0f,
        };
        _registry["jackpot"] = new Dictionary
        {
            ["id"] = "jackpot",
            ["name"] = "Jackpot",
            ["description"] = "Doubles the coin reward at the end of this round.",
            ["category"] = "modifier",
            ["price"] = 50,
            ["duration_ms"] = 300000,
            ["kind"] = "coin_jackpot",
            ["factor"] = 2.0f,
        };
        _registry["pleasure_band"] = new Dictionary
        {
            ["id"] = "pleasure_band",
            ["name"] = "Pleasure Band Clamp",
            ["description"] = "Confines the script to the middle 30-70% of the stroke range.",
            ["category"] = "modifier",
            ["price"] = 35,
            ["duration_ms"] = 25000,
            ["kind"] = "clamp",
            ["min"] = 30,
            ["max"] = 70,
        };
        _registry["wildcard"] = new Dictionary
        {
            ["id"] = "wildcard",
            ["name"] = "Wildcard",
            ["description"] = "Activates a random modifier - could be anything. A cheap gamble.",
            ["category"] = "modifier",
            ["price"] = 20,
            ["duration_ms"] = 30000,
            ["kind"] = "wildcard",
        };
        // Utility item — saves progress at the start of the current round and
        // is consumed. Locked out during boss rounds (because the inventory
        // button itself is disabled during bosses). Doesn't apply a runtime
        // effect; GameLoop catches the SaveRequested signal and writes the
        // save file via JourneySaveService.
        _registry["safe_word"] = new Dictionary
        {
            ["id"] = "safe_word",
            ["name"] = "The Safe Word",
            ["description"] = "Saves your run at the start of the current round. One-time save — used up when you resume.",
            ["category"] = "utility",
            ["price"] = 120,
            ["duration_ms"] = 0,
            ["kind"] = "save_now",
        };
        // Key — held until spent at an item-conditional fork; not manually
        // activatable (see ActivateItem). Mirrors data/shop_items.json.
        _registry["key"] = new Dictionary
        {
            ["id"] = "key",
            ["name"] = "Key",
            ["description"] = "Opens a locked fork path. Consumed when the path is taken.",
            ["category"] = "utility",
            ["price"] = 50,
            ["duration_ms"] = 0,
            ["kind"] = "key",
        };
        // Bail Out — ends the current round for nothing. Manually activated, consumed on use.
        // Mirrors data/shop_items.json.
        _registry["skip_round"] = new Dictionary
        {
            ["id"] = "skip_round",
            ["name"] = "Bail Out",
            ["description"] = "Ends the current round immediately. It counts as played, but pays no coins, score or reward. Consumed when used.",
            ["category"] = "utility",
            ["price"] = 70,
            ["duration_ms"] = 0,
            ["kind"] = "skip_round",
        };
        // Cleanse — held until used on a cursed round; not manually activatable
        // (see ActivateItem). Mirrors data/shop_items.json.
        _registry["cleanse"] = new Dictionary
        {
            ["id"] = "cleanse",
            ["name"] = "Cleanse",
            ["description"] = "Lifts the curse on a cursed round for free. Consumed when used.",
            ["category"] = "utility",
            ["price"] = 60,
            ["duration_ms"] = 0,
            ["kind"] = "cleanse",
        };
    }

    // --- Registry access -------------------------------------------------------

    // Returns all registered item IDs in insertion order.
    public Array GetAllItemIds()
    {
        var ids = new Array();

        foreach (var key in _registry.Keys)
            ids.Add(key);
        foreach (var key in _journeyItems.Keys)
            ids.Add(key);

        return ids;
    }

    // Built-in registry ids only (no journey-scoped items). The BUILDER uses this: it merges these
    // with its OWN live journey-item model, so it must not also pull in _journeyItems (play-state left
    // over from a test-play — which would double-count this journey's items and leak another journey's).
    public Array GetBuiltinItemIds()
    {
        var ids = new Array();
        foreach (var key in _registry.Keys)
            ids.Add(key);
        return ids;
    }

    // Replaces the journey-scoped item set from the journey's Items block ([{id, name, description,
    // category, price, duration_ms, effects:[…]}, …]). Called on every journey load (fresh or
    // resumed), so it fully clears the previous journey's items first.
    public void LoadJourneyItems(Array items)
    {
        _journeyItems.Clear();
        foreach (var itemVar in items)
        {
            var item = itemVar.AsGodotDictionary();
            var id = item.ContainsKey("id") ? item["id"].AsString() : "";
            if (id != "")
                _journeyItems[id] = item;
        }
    }

    // Returns the data dictionary for the given item ID, or an empty dict if unknown.
    public Dictionary GetItemData(string id)
    {
        if (id != null && _registry.ContainsKey(id))
            return _registry[id].AsGodotDictionary();
        if (id != null && _journeyItems.ContainsKey(id))
            return _journeyItems[id].AsGodotDictionary();
        return new Dictionary();
    }

    // ---------------------------------------------------------------------------
    // Inventory (owned, not-yet-activated items)
    // ---------------------------------------------------------------------------

    private readonly List<Dictionary> _items = new();

    // Active effects: one entry per activation, with absolute end time on engine clock (ms).
    private readonly List<Dictionary> _active = new();

    // Boss-round forced effects. These never expire on the timer — they are added
    // when a boss round begins and removed wholesale via ClearBossEffects() when it
    // ends. GetActiveEffects() returns them alongside _active so every consumer
    // (FunscriptPlayer, ScoreService, the HUD chips) sees them transparently.
    private readonly List<Dictionary> _bossEffects = new();

    private double _nowMs = 0.0;

    // Turns item effects into what THIS player gets in THIS round (JourneyData.express_effects): a
    // multi-axis effect they can't feel becomes its stroke twin, and a kept Pose or Vortex is stamped with
    // the axes it drives — the same rule a round's own effects follow. Set by GameLoop for the run; unset
    // (a test-play stub, a menu), effects apply as authored.
    private Callable _effectExpresser;

    // An active item effect keeps the effect as authored under this key, so it can be expressed again
    // for each round it lasts into (ReexpressItemEffects) — it may be used between rounds, or outlast the
    // round it was used in.
    private const string AuthoredKey = "_authored";

    /// GameLoop's hook for expressing item effects per round and device (see _effectExpresser). Pass a
    /// default Callable to clear it.
    public void SetEffectExpresser(Callable expresser) => _effectExpresser = expresser;

    // One item effect as this player gets it in the current round; as authored when no expresser is set.
    private Dictionary _Express(Dictionary authored)
    {
        if (!(_effectExpresser.Target is GodotObject owner) || !GodotObject.IsInstanceValid(owner))
            return authored;
        var expressed = _effectExpresser.Call(new Array { authored }).AsGodotArray();
        return expressed.Count > 0 ? expressed[0].AsGodotDictionary() : authored;
    }

    /// Re-expresses every active item effect for the round now loading — GameLoop calls this once it
    /// knows what the round gives the multi-axis modifiers to act on. Timing is kept; only what the effect
    /// does is redone, so an axis curse used on a storyboard, or one lasting into the next round, follows
    /// the round it actually plays in.
    public void ReexpressItemEffects()
    {
        bool changed = false;
        for (int i = 0; i < _active.Count; i++)
        {
            var current = _active[i];
            if (!current.ContainsKey(AuthoredKey))
                continue;
            var authored = current[AuthoredKey].AsGodotDictionary();
            var fresh = _MakeActiveEffect(
                current["id"].AsString(), current["name"].AsString(), _Express(authored),
                current["duration_ms"].AsInt32());
            fresh["start_time_ms"] = current["start_time_ms"];
            fresh["end_time_ms"] = current["end_time_ms"];
            fresh[AuthoredKey] = authored;
            _active[i] = fresh;
            changed = true;
        }
        if (changed)
            EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // When true, the effect clock is frozen — _nowMs stops advancing so active
    // effects neither expire nor visibly count down. Driven by GameLoop while the
    // round is paused (pause button / Options overlay) so timed effects are not
    // drained while no round is playing.
    private bool _paused = false;

    // Freeze or resume the active-effect countdown. Idempotent.
    public void SetPaused(bool paused) => _paused = paused;

    public override void _Process(double delta)
    {
        if (_paused)
            return;

        _nowMs += delta * 1000.0;

        bool removed = false;
        for (int i = _active.Count - 1; i >= 0; i--)
        {
            if (_active[i]["end_time_ms"].AsDouble() <= _nowMs)
            {
                _active.RemoveAt(i);
                removed = true;
            }
        }

        if (removed)
            EmitSignal(SignalName.ActiveEffectsChanged);
    }

    public void Reset()
    {
        _items.Clear();
        _active.Clear();
        _bossEffects.Clear();
        // Clear any stale pause state — a player can quit to menu mid-pause,
        // which would otherwise leave the effect clock frozen for the next journey.
        _paused = false;
        EmitSignal(SignalName.InventoryChanged);
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // --- Inventory ----------------------------------------------------------

    public Array GetItems()
    {
        var arr = new Array();
        foreach (var item in _items)
            arr.Add(item);

        return arr;
    }

    public void AddItem(string id)
    {
        var data = GetItemData(id);
        if (data.Count == 0)
            return;

        _items.Add(data);
        EmitSignal(SignalName.InventoryChanged);
    }

    // True if the player currently holds at least one item with this id. Used by
    // Sacrifice forks (gating) and item-Conditional forks (the ownership check).
    public bool OwnsItem(string id)
    {
        foreach (var item in _items)
            if (item.ContainsKey("id") && item["id"].AsString() == id)
                return true;
        return false;
    }

    // Removes one held item with this id. Returns true if one was removed. Used
    // when a Sacrifice fork path is chosen.
    public bool ConsumeItem(string id)
    {
        for (int i = 0; i < _items.Count; i++)
        {
            if (_items[i].ContainsKey("id") && _items[i]["id"].AsString() == id)
            {
                _items.RemoveAt(i);
                EmitSignal(SignalName.InventoryChanged);
                return true;
            }
        }
        return false;
    }

    // ─── Save / Resume ────────────────────────────────────────────────────
    //
    // Inventory portion of the journey save record. Only owned (unactivated)
    // items are persisted — active effects are deliberately NOT carried
    // across saves so the player gets a clean modifier slate on resume.

    // Captures the current owned-inventory list for inclusion in the save
    // payload. Same shape GetItems() exposes; we keep a dedicated method so
    // the save callsite is explicit about intent.
    public Array CaptureSaveData() => GetItems();

    // Restores an inventory list from a save record. Each entry is looked up
    // fresh by ID, among the built-in items and the journey's own, so edits made
    // since the save (item removed, price changed, description rewritten) take
    // effect on resume. Saved IDs that no longer exist are silently dropped.
    //
    // The journey's own items must be loaded first (LoadJourneyItems), or every
    // custom item the player owned is dropped as unknown.
    //
    // Effects still running from an earlier run are cleared: the resumed run
    // starts with a clean modifier slate, as the save promises.
    public void LoadFromSave(Array savedItems)
    {
        _items.Clear();
        _active.Clear();
        _bossEffects.Clear();
        _paused = false;
        foreach (var entry in savedItems)
        {
            if (entry.VariantType != Variant.Type.Dictionary)
                continue;
            var saved = entry.AsGodotDictionary();
            string id = saved.ContainsKey("id") ? saved["id"].AsString() : "";
            if (id == "")
                continue;
            var current = GetItemData(id);
            if (current.Count > 0)
                _items.Add(current);
            // else: no item has this id any more — silently drop. Common
            // after a content update that removes or renames an item.
        }
        EmitSignal(SignalName.InventoryChanged);
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // The owned items and the player's running effects with the effect clock, as a round begins. RESTART ROUND
    // puts them back (GameLoop): an item used in the round is owned again, and an effect that was running has
    // the time left it had then, since the clock goes back with it. A round's own boss effects are not kept:
    // the round installs them again as it starts.
    public Dictionary CaptureRoundStart()
    {
        // A new round: the Wildcard rolls kept are for it.
        _wildcardRollsThisRound.Clear();
        _wildcardRollsToReplay.Clear();
        var items = new Array();
        foreach (var item in _items)
            items.Add(item.Duplicate(true));
        var active = new Array();
        foreach (var effect in _active)
            active.Add(effect.Duplicate(true));
        return new Dictionary { ["items"] = items, ["active"] = active, ["now_ms"] = _nowMs };
    }

    public void RestoreRoundStart(Dictionary snapshot)
    {
        _items.Clear();
        if (snapshot.ContainsKey("items"))
            foreach (var item in snapshot["items"].AsGodotArray())
                if (item.VariantType == Variant.Type.Dictionary)
                    _items.Add(item.AsGodotDictionary().Duplicate(true));
        _active.Clear();
        if (snapshot.ContainsKey("active"))
            foreach (var effect in snapshot["active"].AsGodotArray())
                if (effect.VariantType == Variant.Type.Dictionary)
                    _active.Add(effect.AsGodotDictionary().Duplicate(true));
        if (snapshot.ContainsKey("now_ms"))
            _nowMs = snapshot["now_ms"].AsDouble();
        // A Wildcard used in the round is owned again; used again, it draws what it drew before, in the same
        // order, so a restart is no second roll.
        _wildcardRollsToReplay.Clear();
        foreach (var id in _wildcardRollsThisRound)
            _wildcardRollsToReplay.Enqueue(id);
        _wildcardRollsThisRound.Clear();
        EmitSignal(SignalName.InventoryChanged);
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // The Wildcard draws made since the round began (item ids, in order), and those a restarted round makes
    // again in their place.
    private readonly List<string> _wildcardRollsThisRound = new();
    private readonly Queue<string> _wildcardRollsToReplay = new();

    // Removes the item at slotIndex and starts its effect timer immediately.
    // Set by GameLoop while an authored boss ATTACK owns the device. An override item may not interrupt
    // one: the encounter is the authored thing, and the override engine replaces a running takeover with
    // a later one — so without this the item would silently cut the boss's attack short. Checked BEFORE
    // the item is removed from the inventory, so a refused attempt costs the player nothing.
    public bool DeviceHeldByAttack { get; set; }

    public bool ActivateItem(int slotIndex)
    {
        if (slotIndex < 0 || slotIndex >= _items.Count)
            return false;

        var item = _items[slotIndex];

        // Keys and Cleanses aren't manually usable — a Key is consumed at an
        // item-conditional fork, a Cleanse via the cursed-round cleanse button.
        // Refuse activation so the player can't waste one.
        string itemKind = item.ContainsKey("kind") ? item["kind"].AsString() : "";
        if (itemKind == "key" || itemKind == "cleanse")
            return false;

        string itemCategory = item.ContainsKey("category") ? item["category"].AsString() : "";
        if (DeviceHeldByAttack && itemCategory == "override")
        {
            EmitSignal(SignalName.ItemRefused, "The boss has the device. Wait for the attack to finish.");
            return false;
        }

        _items.RemoveAt(slotIndex);
        EmitSignal(
            SignalName.ItemActivated,
            item.ContainsKey("id") ? item["id"].AsString() : "",
            itemKind
        );

        // save_now is an instantaneous utility — it doesn't enter the active-
        // effect list, it just fires a signal for GameLoop to handle and is
        // consumed. Boss-round lockout is enforced by the inventory UI (which
        // disables item use during bosses) so the activation-side code doesn't
        // need its own boss check.
        if (item.ContainsKey("kind") && item["kind"].AsString() == "save_now")
        {
            EmitSignal(SignalName.SaveRequested);
            EmitSignal(SignalName.InventoryChanged);
            return true;
        }

        // skip_round is the same instantaneous shape: GameLoop ends the round with no payout.
        if (itemKind == "skip_round")
        {
            EmitSignal(SignalName.SkipRoundRequested);
            EmitSignal(SignalName.InventoryChanged);
            return true;
        }

        // Override items hand off to GameLoop's takeover coordinator (it loads the bundled funscript and
        // plays it over the round). A PLAIN override is done here; one that ALSO bundles effects falls
        // through to apply them (for the override's duration) alongside the device takeover.
        if ((item.ContainsKey("category") ? item["category"].AsString() : "") == "override")
        {
            EmitSignal(SignalName.OverrideActivated, item.ContainsKey("id") ? item["id"].AsString() : "");
            if (!item.ContainsKey("effects") || item["effects"].AsGodotArray().Count == 0)
            {
                EmitSignal(SignalName.InventoryChanged);
                return true;
            }
        }

        // Wildcard resolves to a random concrete modifier at activation time: the
        // rolled effect supplies the kind + params, the displayed name reveals
        // what was rolled. Every other item is its own effect source.
        var source = item;
        string displayName = item.ContainsKey("name") ? item["name"].AsString() : "";
        if (item.ContainsKey("kind") && item["kind"].AsString() == "wildcard")
        {
            var rolled = _RollWildcard();
            if (rolled.Count > 0)
            {
                source = rolled;
                string rolledName = rolled.ContainsKey("name") ? rolled["name"].AsString() : "";
                if (rolledName != "")
                    displayName = $"Wildcard: {rolledName}";
            }
        }

        int duration = item.ContainsKey("duration_ms") ? item["duration_ms"].AsInt32() : 0;
        string itemId = item.ContainsKey("id") ? item["id"].AsString() : "";

        // A journey item carries an "effects" bundle (several tuned effects); a built-in item is a
        // single kind. Push one active effect per effect in the bundle (all sharing the item's
        // duration), else the single kind. Consumers match on `kind`, so N entries apply independently.
        var bundle = source.ContainsKey("effects") ? source["effects"].AsGodotArray() : null;
        // score_add is INSTANTANEOUS and is summed out here rather than pushed onto _active: it has
        // nothing to apply over a duration, and leaving it in the active list would put a HUD chip on
        // screen for an effect that finished the moment it started.
        int scoreAdd = 0;
        if (bundle != null && bundle.Count > 0)
        {
            foreach (var effVar in bundle)
            {
                var eff = effVar.AsGodotDictionary();
                if ((eff.ContainsKey("kind") ? eff["kind"].AsString() : "") == "score_add")
                {
                    scoreAdd += eff.ContainsKey("amount") ? eff["amount"].AsInt32() : 0;
                    continue;
                }
                var active = _MakeActiveEffect(itemId, displayName, _Express(eff), duration);
                active[AuthoredKey] = eff;
                _active.Add(active);
            }
        }
        else if ((source.ContainsKey("kind") ? source["kind"].AsString() : "") == "score_add")
        {
            scoreAdd += source.ContainsKey("amount") ? source["amount"].AsInt32() : 0;
        }
        else
        {
            _active.Add(_MakeActiveEffect(itemId, displayName, source, duration));
        }

        // The SOUND comes from the item the player actually clicked, not from a wildcard's rolled
        // modifier: they chose that card and should hear it, whatever it turned out to do.
        EmitSignal(
            SignalName.ItemUsed,
            new Godot.Collections.Dictionary
            {
                ["id"] = itemId,
                ["score_add"] = scoreAdd,
                ["sound"] = item.ContainsKey("sound") ? item["sound"].AsString() : "",
                ["sound_volume"] = item.ContainsKey("sound_volume")
                    ? item["sound_volume"].AsSingle()
                    : 1.0f,
            }
        );

        EmitSignal(SignalName.InventoryChanged);
        EmitSignal(SignalName.ActiveEffectsChanged);
        return true;
    }

    // Builds one active-effect entry from an effect source (a built-in item or a bundle effect): the
    // timing fields plus every tuning param (factor/min/max/…) carried through generically, so any
    // kind's params reach the consumers. Meta keys (name/price/category/…) are skipped.
    private Dictionary _MakeActiveEffect(string id, string name, Dictionary src, int duration)
    {
        string kind = src.ContainsKey("kind") ? src["kind"].AsString() : "";
        // coin_jackpot / coin_penalty are settled at the NEXT round end (GameLoop reads and then
        // consumes them there), NOT on a wall clock. They must outlast the item's timer — a short
        // bundle duration (default 30s) would otherwise drop the coin effect before the round paid
        // out, so nothing applied. They persist until consumed; every other kind stays timed.
        bool persistToRoundEnd = kind == "coin_jackpot" || kind == "coin_penalty";
        var effect = new Dictionary
        {
            ["id"] = id,
            ["name"] = name,
            ["kind"] = src.ContainsKey("kind") ? src["kind"] : "",
            ["duration_ms"] = duration,
            ["end_time_ms"] = persistToRoundEnd ? double.MaxValue : _nowMs + duration,
            ["start_time_ms"] = _nowMs,
        };
        foreach (var k in src.Keys)
        {
            var ks = k.AsString();
            if (ks != "kind" && ks != "name" && ks != "desc" && ks != "description"
                && ks != "id" && ks != "duration_ms" && ks != "price"
                && ks != "category" && ks != "image" && ks != "effects")
                effect[ks] = src[k];
        }
        return effect;
    }

    // Picks a random modifier dict from the registry for the Wildcard item.
    // Excludes the wildcard itself and coin_jackpot — the latter's payout relies
    // on a long lifetime that the wildcard's shorter duration would cut short.
    private Dictionary _RollWildcard()
    {
        Dictionary rolled = null;
        while (rolled == null && _wildcardRollsToReplay.Count > 0)
        {
            string replayed = _wildcardRollsToReplay.Dequeue();
            if (_registry.ContainsKey(replayed))
                rolled = _registry[replayed].AsGodotDictionary();
        }
        rolled ??= _RollWildcardAtRandom();
        if (rolled.ContainsKey("id"))
            _wildcardRollsThisRound.Add(rolled["id"].AsString());
        return rolled;
    }

    private Dictionary _RollWildcardAtRandom()
    {
        var pool = new List<Dictionary>();
        foreach (var key in _registry.Keys)
        {
            var d = _registry[key].AsGodotDictionary();
            string kind = d.ContainsKey("kind") ? d["kind"].AsString() : "";
            if (kind != "" && kind != "wildcard" && kind != "coin_jackpot")
                pool.Add(d);
        }
        if (pool.Count == 0)
            return new Dictionary();
        return pool[(int)(GD.Randi() % (uint)pool.Count)];
    }

    // --- Active effects -------------------------------------------------------

    public Array GetActiveEffects()
    {
        var activeEffects = new Array();
        foreach (var fx in _active)
            activeEffects.Add(fx);
        foreach (var fx in _bossEffects)
            activeEffects.Add(fx);

        return activeEffects;
    }

    // Clears player-activated effects only — leaves boss effects and owned
    // inventory items untouched. Used to give a boss round a clean slate.
    public void ClearActiveEffects()
    {
        if (_active.Count == 0)
            return;
        _active.Clear();
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Installs a set of boss-round forced effects. Each entry must be a complete
    // effect dictionary (kind + params + display name). They apply for the whole
    // boss round and are removed with ClearBossEffects().
    public void AddBossEffects(Array effects)
    {
        foreach (var fx in effects)
        {
            if (fx.VariantType == Variant.Type.Dictionary)
                _bossEffects.Add(fx.AsGodotDictionary());
        }
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Removes all boss-round forced effects. Called when a boss round ends.
    public void ClearBossEffects()
    {
        if (_bossEffects.Count == 0)
            return;
        _bossEffects.Clear();
        EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Key stamped onto boss effects installed by AddBossEffectsFrom, so the same set can be lifted
    // again later. Underscore-prefixed like the other internal bookkeeping keys (_ref).
    private const string SourceIdKey = "_source_id";

    // Installs boss effects tagged with `sourceId`, so they can be removed as a group later without
    // disturbing anything else. This is what lets a BOSS TIMELINE apply an effect for a bounded WINDOW:
    // AddBossEffectsFrom when the window opens, RemoveBossEffectsFrom when it closes. Plain
    // AddBossEffects stays the whole-round path and is untouched.
    //
    // Each entry is DUPLICATED before tagging: the caller's dictionary is authored data that may be
    // reused (a preset dropped on the timeline twice), and stamping the original would leak this
    // bookkeeping back into it.
    public void AddBossEffectsFrom(string sourceId, Array effects)
    {
        bool added = false;
        foreach (var fx in effects)
        {
            if (fx.VariantType != Variant.Type.Dictionary)
                continue;
            var copy = fx.AsGodotDictionary().Duplicate(true);
            copy[SourceIdKey] = sourceId;
            _bossEffects.Add(copy);
            added = true;
        }

        if (added)
            EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Removes every boss effect installed under `sourceId`. Untagged effects — the whole-round set from
    // AddBossEffects — are never touched, so closing a timeline window cannot strip the round's own
    // forced modifiers. A no-op when that source has nothing installed (a window closing twice, or one
    // whose effects were already cleared at round end).
    public void RemoveBossEffectsFrom(string sourceId)
    {
        bool removed = false;
        for (int i = _bossEffects.Count - 1; i >= 0; i--)
        {
            if (
                _bossEffects[i].ContainsKey(SourceIdKey)
                && _bossEffects[i][SourceIdKey].AsString() == sourceId
            )
            {
                _bossEffects.RemoveAt(i);
                removed = true;
            }
        }

        if (removed)
            EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Immediately removes every active effect of the given kind. Used by GameLoop
    // to consume coin_jackpot effects right after they pay out, so a single
    // jackpot only ever doubles one round's reward.
    public void ConsumeEffects(string kind)
    {
        bool removed = false;
        for (int i = _active.Count - 1; i >= 0; i--)
        {
            if (_active[i].ContainsKey("kind") && _active[i]["kind"].AsString() == kind)
            {
                _active.RemoveAt(i);
                removed = true;
            }
        }

        if (removed)
            EmitSignal(SignalName.ActiveEffectsChanged);
    }

    // Remaining seconds for the chip countdown text. Returns 0 if expired.
    public double GetRemainingSeconds(Dictionary effect)
    {
        double end = effect.ContainsKey("end_time_ms") ? effect["end_time_ms"].AsDouble() : 0.0;
        return System.Math.Max(0.0, (end - _nowMs) / 1000.0);
    }
}
