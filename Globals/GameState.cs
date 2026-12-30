using Godot;
using Godot.Collections;
using System.Collections.Generic;
using System.Linq;

// Runtime journey driver. Walks the DAG produced by JourneyScanner.parse_graph
// ({start, nodes} + journey meta): the current node id advances along out-edges,
// and a fork node resolves by picking one of its edges. This replaced the old
// pre-spliced sequence + fork_end sentinel model — migrated journeys play identically.
public partial class GameState : Node
{
    // The combined dict from parse_graph: journey meta + the graph under start/nodes
    // (+ the legacy nested arrays during the Phase-2 transition, which the map/catalogue
    // still read). The runtime only touches start/nodes.
    public Dictionary Journey { get; private set; } = new Dictionary();

    private Dictionary _nodes = new Dictionary();   // id -> { type, data, out:[{to,...}] }
    private string _currentId = "";

    // The last node the walker entered. Once the run is done the current id is "", and this is the node the
    // run ended on: a sequel can start according to it (ReachedNode).
    private string _lastEnteredId = "";
    // The fork choice that ended the run, as its index among the fork's choices; -1 when the run did not
    // end on a choice that leads nowhere (ReachedChoice).
    private int _reachedChoice = -1;

    // Boolean run flags: set by playing a node (data.set_flags) or taking a fork choice (edge.set_flags),
    // read by flag-conditional forks (HasFlag), and carried in the save record. Cleared on a fresh start.
    private HashSet<string> _flags = new();

    // Fired when a counter's value changes via set_counters (NOT on save-restore or seeding, which
    // reinstate values silently). GameLoop shows the transient top-right pop for journey-"shown"
    // counters from this. `delta` is the signed change; `value` the new total.
    [Signal]
    public delegate void CounterChangedEventHandler(string name, int value, int delta);

    // Named integer counters (belt notches, arousal, satisfied partners, …): the numeric sibling of
    // _flags. Bumped by a node's / fork edge's set_counters ({name: delta}), read by counter-conditional
    // forks (CounterValue) and optionally shown on the HUD, and carried in the save record. A missing
    // counter reads as 0, so a threshold works before anything has bumped it. Cleared on a fresh start.
    private System.Collections.Generic.Dictionary<string, int> _counters = new();

    // Bounds for the journey's DECLARED counters (journey.counters), cached from Journey whenever it
    // is set so a clamp costs a lookup rather than a walk of the registry on every write. A counter
    // with no entry here is unbounded — which is every counter in a journey written before the
    // registry, and any name an author never declared.
    private System.Collections.Generic.Dictionary<string, (int Min, int Max)> _counterBounds = new();

    // Per-loop iteration counts (loop node id → how many times its body has run this pass). Bumped each time
    // the walker reaches a loop node; reset to 0 when that loop exits (so a later re-entry counts fresh).
    // Rides the save record so a resume mid-loop keeps its iteration progress. Cleared on a fresh start.
    private System.Collections.Generic.Dictionary<string, int> _loopCounts = new();

    // The most passes a Loop End allows when it names no limit of its own (mirrors LoopRules.DEFAULT_CAP).
    // A loop always leaves at its limit, whatever its exit rules say, so a body that can never meet them
    // cannot hold the player for good.
    private const int DefaultLoopCap = 50;

    // For each Loop Start the run has passed, how many rounds were finished at that moment (Loop Start id →
    // count). A loop's score rule adds up the rounds finished since: the score of this pass of the body.
    // Rides the save record. Cleared on a fresh start.
    private System.Collections.Generic.Dictionary<string, int> _loopPassFirstRound = new();

    // The count drawn for each "between N and M loops" rule (RolledCountKey → count). Drawn the first time
    // the rule is read after the loop is entered and kept until the loop is left, so the target does not
    // move between passes. Rides the save record, so a resume does not draw again. Cleared on a fresh start.
    private System.Collections.Generic.Dictionary<string, int> _loopRolledCounts = new();

    // Node ids the player has landed on this run (added in EnterCurrent). Drives the map's fog-of-war
    // reveal and rides the save record so a resumed run keeps what was found. Cleared on a fresh start —
    // discovery is per-run.
    private HashSet<string> _discovered = new();

    // Video clips already drawn by NO-REPEAT pool rounds this run (keyed by pooled video_path). A
    // no-repeat pool skips clips in here, so two copies of the same pool don't show the same video.
    // Rides the save record (per-run, but persists across resume). Cleared on a fresh start.
    private HashSet<string> _playedPoolClips = new();

    // The run's seed for mini-games (MINIGAMES_DESIGN.md → "Randomness"): drawn fresh for every new run
    // and carried in the save record, so a resumed run lays out its games from the same seed. Each placed
    // game mixes it with its own id and the attempt number (MiniGameResolver.attempt_seed).
    private int _runSeed = 0;

    // Attempts started at each placed mini-game this run (node or moment id → count). A reload counts as
    // an attempt too, so it rides the save record: quitting after seeing a layout can't replay it.
    private System.Collections.Generic.Dictionary<string, int> _miniGameAttempts = new();

    // A mini-game was played with the player's assist on this run. Rides the save record, so a resume keeps it.
    private bool _miniGameAssisted = false;

    // Round nodes entered so far this run = the 1-based "current round number". A DAG is
    // acyclic, so each node is entered at most once — no double counting.
    private int _roundsEntered = 0;

    // Chronological play log (shape unchanged): fork_choice / round / minigame entries. "depth" is the
    // node's tree-nesting depth (stamped by build_graph), reproducing the old fork_depth so
    // the end screen indents nested forks. Author-rewired convergence (Phase 3) could make
    // depth ambiguous, but migrated tree journeys are exact.
    private List<Dictionary> _playLog = new();

    // 1-based number of the current round among round-type nodes entered so far.
    public int RoundNumber => _roundsEntered;

    public void StartJourney(Dictionary data)
    {
        Journey = data;
        _nodes = data.ContainsKey("nodes") ? data["nodes"].AsGodotDictionary() : new Dictionary();
        _currentId = data.ContainsKey("start") ? data["start"].AsString() : "";
        _lastEnteredId = "";
        _reachedChoice = -1;
        _roundsEntered = 0;
        _playLog.Clear();
        _flags.Clear();
        _counters.Clear();
        _loopCounts.Clear();
        _loopPassFirstRound.Clear();
        _loopRolledCounts.Clear();
        _discovered.Clear();
        _playedPoolClips.Clear();
        _miniGameAttempts.Clear();
        _miniGameAssisted = false;
        _runSeed = NewRunSeed();
        RebuildCounterBounds();
        SeedCounterStarts();
        EnterCurrent();
    }

    // Test-play "from here": teleport the walker to a node id (the DAG lets us jump
    // without replaying fork decisions — we just set the current node and recount).
    // Returns false, leaving the position at the journey start, when the id isn't in
    // the graph (e.g. a stale selection). RoundNumber restarts from this node.
    // Counters start RAW — at 0, inside their declared limits — not at their starting values: those
    // belong to the journey's start, and carrying them to a node mid-journey tested a state no run
    // could reach there. The builder's test seeds then set any counter the author wants.
    public bool SeekToNode(string nodeId) => RestartAt(nodeId, counterStarts: false);

    // A real run that begins at `nodeId` instead of the journey's START: a sequel continued from an ending
    // of the earlier journey (JourneySequel.start_node_for). Unlike SeekToNode, counters take their
    // starting values, since this is the start of a run and not a jump into the middle of one; what the
    // run carries over from the earlier journey is applied after this (GameLoop._ready). Returns false,
    // leaving the run at START, when the id isn't a node.
    public bool BeginAtNode(string nodeId) => RestartAt(nodeId, counterStarts: true);

    private bool RestartAt(string nodeId, bool counterStarts)
    {
        if (nodeId == "" || !_nodes.ContainsKey(nodeId))
            return false;
        _currentId = nodeId;
        _lastEnteredId = "";
        _reachedChoice = -1;
        _roundsEntered = 0;
        _playLog.Clear();
        _flags.Clear();
        _counters.Clear();
        _loopCounts.Clear();
        _loopPassFirstRound.Clear();
        _loopRolledCounts.Clear();
        _discovered.Clear();
        _playedPoolClips.Clear();
        _miniGameAttempts.Clear();
        _miniGameAssisted = false;
        _runSeed = NewRunSeed();
        if (counterStarts)
            SeedCounterStarts();
        else
            SeedCounterFloors();
        EnterCurrent();
        return true;
    }

    // ---------------------------------------------------------------------------
    // Walking
    // ---------------------------------------------------------------------------

    private Dictionary NodeOf(string id) =>
        (id != "" && _nodes.ContainsKey(id)) ? _nodes[id].AsGodotDictionary() : new Dictionary();

    private Array OutEdges(string id)
    {
        var n = NodeOf(id);
        return n.ContainsKey("out") ? n["out"].AsGodotArray() : new Array();
    }

    private string TypeOf(string id)
    {
        var n = NodeOf(id);
        return n.ContainsKey("type") ? n["type"].AsString() : "";
    }

    // Bumps the round counter when the node we just landed on is a round.
    private void CountIfRound()
    {
        if (TypeOf(_currentId) == "round")
            _roundsEntered++;
    }

    // Landing on the current node: bump the round count and apply any flags its data sets.
    // Flags apply on ARRIVAL (a "you've been here" mark). COUNTERS do not — they are bestowed when the
    // node COMPLETES (round end, storyboard/shop close), via ApplyCurrentNodeCounters called by GameLoop.
    // That gives a counter the "you finished this → tally it" meaning the author expects, and keeps its
    // HUD pop from being buried under the storyboard/shop overlay that opens the instant you arrive.
    private void EnterCurrent()
    {
        if (_currentId != "") _discovered.Add(_currentId);   // map fog-of-war: this node is now discovered
        if (_currentId != "") _lastEnteredId = _currentId;
        CountIfRound();
        var n = NodeOf(_currentId);
        if (n.ContainsKey("data"))
            ApplyFlags(n["data"].AsGodotDictionary());
    }

    // Bestows the CURRENT node's set_counters — GameLoop calls this at a node's completion (round end,
    // storyboard/shop close, checkpoint continue), so counters land at the END of a node, not on arrival.
    // Fork-edge counters keep their own path (ResolveFork), since a fork "completes" when a choice is made.
    public void ApplyCurrentNodeCounters()
    {
        var n = NodeOf(_currentId);
        if (n.ContainsKey("data"))
        {
            var d = n["data"].AsGodotDictionary();
            ApplyCounters(d);
            ApplyItemRemovals(d);  // node's remove_items — bestowed at completion, alongside counters
        }
    }

    // Adds src["set_flags"] to the run's flag set and removes src["clear_flags"] from it (a node's data or
    // a fork edge). clear_flags carries the "-flag" entries from the SETS FLAGS field. Both are idempotent
    // (add/remove of a set), so a resume that re-enters this node is harmless — unlike ApplyItemRemovals.
    private void ApplyFlags(Dictionary src)
    {
        if (src.ContainsKey("set_flags"))
            foreach (var f in src["set_flags"].AsGodotArray())
            {
                var name = f.AsString();
                if (name != "") _flags.Add(name);
            }
        if (src.ContainsKey("clear_flags"))
            foreach (var f in src["clear_flags"].AsGodotArray())
            {
                var name = f.AsString();
                if (name != "") _flags.Remove(name);
            }
    }

    // Removes one held copy of each id in src["remove_items"] (InventoryService.ConsumeItem). Applied ONLY
    // at node COMPLETION / fork CHOICE — never on arrival — so a resume re-entering a node can't re-consume
    // (removal isn't idempotent). A missing item is a silent no-op.
    private void ApplyItemRemovals(Dictionary src)
    {
        if (!src.ContainsKey("remove_items")) return;
        var inv = GetNodeOrNull<InventoryService>("/root/InventoryService");
        if (inv == null) return;
        foreach (var it in src["remove_items"].AsGodotArray())
        {
            var id = it.AsString();
            if (id != "") inv.ConsumeItem(id);
        }
    }

    // Reads journey.counters into _counterBounds. Called wherever Journey is assigned, since the
    // bounds belong to the journey rather than to the run.
    private void RebuildCounterBounds()
    {
        _counterBounds.Clear();
        if (!Journey.ContainsKey("counters")) return;
        foreach (var entry in Journey["counters"].AsGodotArray())
        {
            var def = entry.AsGodotDictionary();
            var name = def.ContainsKey("name") ? def["name"].AsString() : "";
            if (name == "") continue;
            var min = def.ContainsKey("has_min") && def["has_min"].AsBool()
                ? def["min"].AsInt32()
                : int.MinValue;
            var max = def.ContainsKey("has_max") && def["has_max"].AsBool()
                ? def["max"].AsInt32()
                : int.MaxValue;
            _counterBounds[name] = (min, max < min ? min : max);
        }
    }

    // Puts every declared counter at its starting value — a pistol begins loaded instead of needing a
    // set_counters on the first node. Silent: a start is the run's initial state, not a change to it,
    // so there is nothing for the HUD to pop.
    private void SeedCounterStarts()
    {
        if (!Journey.ContainsKey("counters")) return;
        foreach (var entry in Journey["counters"].AsGodotArray())
        {
            var def = entry.AsGodotDictionary();
            var name = def.ContainsKey("name") ? def["name"].AsString() : "";
            if (name == "") continue;
            var start = def.ContainsKey("start") ? def["start"].AsInt32() : 0;
            // Clamped first: a counter whose floor is above zero starts AT that floor even when no
            // starting value was given, so its declared range is true from the first frame.
            var seeded = ClampCounter(name, start);
            if (seeded != 0) _counters[name] = seeded;
        }
    }

    // Puts every declared counter at 0 held inside its declared limits (so one whose floor is above 0
    // starts at that floor) — a raw snapshot, ignoring starting values. Test-play "from here" only.
    private void SeedCounterFloors()
    {
        if (!Journey.ContainsKey("counters")) return;
        foreach (var entry in Journey["counters"].AsGodotArray())
        {
            var def = entry.AsGodotDictionary();
            var name = def.ContainsKey("name") ? def["name"].AsString() : "";
            if (name == "") continue;
            var seeded = ClampCounter(name, 0);
            if (seeded != 0) _counters[name] = seeded;
        }
    }

    // `value` brought inside the counter's declared bounds. Undeclared counters pass through, which is
    // what lets every counter write route through here without changing how older journeys behave.
    private int ClampCounter(string name, int value)
    {
        if (!_counterBounds.TryGetValue(name, out var b)) return value;
        return value < b.Min ? b.Min : (value > b.Max ? b.Max : value);
    }

    // Applies src["set_counters"] ({name: delta}) to the run's counters — the numeric analogue of
    // ApplyFlags, called for the same node-data and fork-edge sources. Deltas accumulate, so the
    // same counter bumped on several nodes sums; a delta may be negative.
    private void ApplyCounters(Dictionary src)
    {
        if (!src.ContainsKey("set_counters")) return;
        var deltas = src["set_counters"].AsGodotDictionary();
        foreach (var key in deltas.Keys)
        {
            var name = key.AsString();
            if (name == "") continue;
            var delta = deltas[key].AsInt32();
            _counters.TryGetValue(name, out var cur);
            var next = ClampCounter(name, cur + delta);
            _counters[name] = next;
            // The EFFECTIVE delta, which a bound may have shortened or swallowed whole: firing "-1" at
            // an empty magazine would pop a change on the HUD that did not happen.
            if (next != cur)
                EmitSignal(SignalName.CounterChanged, name, next, next - cur);
        }
    }

    // Applies an item's flag/counter changes — same `set_flags` / `set_counters` shape as a node's
    // data, so a used item can flip a run flag or bump a counter (routing story branches off the
    // player's item choice). Reuses the node appliers, so a counter change still fires CounterChanged
    // for the HUD pop. GameLoop calls this when a one-shot flag/counter item effect is activated.
    // Applies a mini-game tier's (or a retry cost's) flag, counter and item-removal changes — the same keys
    // a node's data uses, through the same appliers, so a counter change still pops on the HUD. Coins, a
    // given item and score are the caller's (GameLoop), which announces them.
    public void ApplyRewardChanges(Dictionary src)
    {
        ApplyFlags(src);
        ApplyCounters(src);
        ApplyItemRemovals(src);
    }

    public void ApplyItemFlagsCounters(Dictionary src)
    {
        ApplyFlags(src);
        ApplyCounters(src);
    }

    // Whether a run flag is currently set (used by flag-conditional fork resolution).
    public bool HasFlag(string name) => _flags.Contains(name);

    // The current value of a named counter (0 if never set) — read by counter-conditional forks and
    // the HUD.
    // Raises one run flag by name. Exists because ApplyFlags is private and its public wrapper is named
    // for items: a boss outcome setting "they beat her" is neither an item nor a node's blanket
    // set_flags, and routing it through either would misdescribe it at the call site.
    public void SetFlag(string name)
    {
        if (!string.IsNullOrEmpty(name))
            _flags.Add(name);
    }

    public int CounterValue(string name) => _counters.TryGetValue(name, out var v) ? v : 0;

    // Absolute set, for INTERNAL bookkeeping that happens to want save persistence — the boss
    // encounter's accumulated damage is the case this exists for. Deliberately does not emit
    // CounterChanged: that signal drives author-facing reactions, and a health bar ticking during a
    // fight is not a counter the author wrote or expects anything to hang off.
    //
    // Unclamped for the same reason: these keys are machine-generated per node, not counters an author
    // declared bounds for, and a bound that happened to share a name would silently cap boss damage.
    public void SetCounterValue(string name, int value)
    {
        if (!string.IsNullOrEmpty(name))
            _counters[name] = value;
    }

    // Records a clip a no-repeat pool round drew, so later copies of that pool skip it.
    public void MarkPoolClipPlayed(string videoPath)
    {
        if (!string.IsNullOrEmpty(videoPath)) _playedPoolClips.Add(videoPath);
    }

    // The set of already-drawn no-repeat pool clips as a Godot set {video_path: true}, for the pure
    // GDScript weight filter (JourneyData.pool_draw_weights).
    public Dictionary PlayedPoolClips()
    {
        var d = new Dictionary();
        foreach (var p in _playedPoolClips)
            d[p] = true;
        return d;
    }

    // Test-play: pre-set flags so a Test-From-Here run can exercise flag-gated forks. Adds on top of
    // whatever the start/seek node already set.
    public void SeedFlags(Array flags)
    {
        foreach (var f in flags)
        {
            var name = f.AsString();
            if (name != "") _flags.Add(name);
        }
    }

    // Test-play companion to SeedFlags: pre-set counter values so a Test-From-Here run can exercise
    // counter-gated forks. `values` is {name: int}, set absolutely (not added) on top of whatever the
    // start/seek node already applied.
    public void SeedCounters(Dictionary values)
    {
        foreach (var key in values.Keys)
        {
            var name = key.AsString();
            // Clamped like any other write — seeding a value the run could never reach would test a
            // journey that does not exist.
            if (name != "") _counters[name] = ClampCounter(name, values[key].AsInt32());
        }
    }

    public Dictionary CurrentItem() => NodeOf(_currentId);

    // The current node's stable id (its graph key) — drives the journey-map marker, which
    // highlights the node by id. "" when the journey is done.
    public string CurrentNodeId() => _currentId;

    // The current node's type ("round"/"shop"/"storyboard"/"fork"); "" when the journey is
    // done. Drives GameLoop's dispatch and the map keying.
    public string CurrentItemType() => TypeOf(_currentId);

    public Dictionary CurrentRound() => DataIfType("round");
    public Dictionary CurrentShop() => DataIfType("shop");
    public Dictionary CurrentStoryboard() => DataIfType("storyboard");
    public Dictionary CurrentMiniGame() => DataIfType("minigame");

    // ---------------------------------------------------------------------------
    // Mini-games
    // ---------------------------------------------------------------------------

    public int RunSeed => _runSeed;

    public bool MiniGameAssisted => _miniGameAssisted;

    public void MarkMiniGameAssisted() => _miniGameAssisted = true;

    private static int NewRunSeed() => (int)(GD.Randi() & 0x7FFFFFFF);

    // Starts a new attempt at the mini-game placed at `placeId` and returns its number (1 for the first).
    public int BeginMiniGameAttempt(string placeId)
    {
        var next = MiniGameAttempts(placeId) + 1;
        _miniGameAttempts[placeId] = next;
        return next;
    }

    // Attempts started so far at `placeId` this run (0 = never played).
    public int MiniGameAttempts(string placeId) =>
        _miniGameAttempts.TryGetValue(placeId, out var n) ? n : 0;

    private Dictionary MiniGameAttemptsDict()
    {
        var d = new Dictionary();
        foreach (var kv in _miniGameAttempts)
            d[kv.Key] = kv.Value;
        return d;
    }

    private Dictionary DataIfType(string type)
    {
        var n = NodeOf(_currentId);
        if (n.ContainsKey("type") && n["type"].AsString() == type)
            return n["data"].AsGodotDictionary();
        return new Dictionary();
    }

    // Moves the walker to the ENTRY node of the off-graph aftercare sequence (round / storyboard / …),
    // reachable only via the FINISH button. Unlike SeekToNode (test-play's "from here" reset), this
    // KEEPS the run state built up during play — the finish node plays after a real playthrough, not
    // restarted from. Its out-edges advance through the sequence like any node, until a node with no
    // exit reaches "done" → the end screen. Returns false (no state change) if the id isn't a node.
    public bool JumpToFinish(string nodeId)
    {
        if (nodeId == "" || !_nodes.ContainsKey(nodeId))
            return false;
        _currentId = nodeId;
        EnterCurrent();
        return true;
    }

    // Reconstructs the paths-shaped fork dict that ForkScreen / ForkResolver / GameLoop
    // expect, from the fork node's meta + its out-edges (one edge == one path). Empty when
    // the current node isn't a fork.
    public Dictionary CurrentFork()
    {
        var node = NodeOf(_currentId);
        if (!(node.ContainsKey("type") && node["type"].AsString() == "fork"))
            return new Dictionary();

        var data = node["data"].AsGodotDictionary();
        // Fork-level counter is the default for every choice; a choice may override it with its own
        // (per-path cond_counter), which lets one fork gate different choices on different counters.
        var forkCounter = data.ContainsKey("cond_counter") ? data["cond_counter"].AsString() : "";

        // "N ROUNDS" per choice now counts only the rounds DISTINCT to that choice — up to where this fork's
        // branches rejoin — so a shared tail after a convergence doesn't inflate every choice. Convergence =
        // any node reachable from two or more of the fork's immediate branches (see ForkConvergence).
        var branchTargets = new System.Collections.Generic.List<string>();
        foreach (var edgeVariant in OutEdges(_currentId))
            branchTargets.Add(edgeVariant.AsGodotDictionary().TryGetValue("to", out var tv) ? tv.AsString() : "");
        var convergence = ForkConvergence(branchTargets);

        var paths = new Array();
        foreach (var edgeVariant in OutEdges(_currentId))
        {
            var e = edgeVariant.AsGodotDictionary();
            var to = e.ContainsKey("to") ? e["to"].AsString() : "";
            var edgeCounter = e.ContainsKey("cond_counter") ? e["cond_counter"].AsString() : "";
            paths.Add(new Dictionary
            {
                ["name"] = e.ContainsKey("name") ? e["name"].AsString() : "",
                ["description"] = e.ContainsKey("description") ? e["description"].AsString() : "",
                ["image_path"] = e.ContainsKey("image_path") ? e["image_path"].AsString() : "",
                ["image_fit"] = e.ContainsKey("image_fit") ? e["image_fit"].AsString() : "",
                ["weight"] = e.ContainsKey("weight") ? e["weight"].AsInt32() : 1,
                ["threshold"] = e.ContainsKey("threshold") ? e["threshold"].AsInt32() : 0,
                ["required_item"] = e.ContainsKey("required_item") ? e["required_item"].AsString() : "",
                ["cost"] = e.ContainsKey("cost") ? e["cost"].AsInt32() : 0,
                ["required_flag"] = e.ContainsKey("required_flag") ? e["required_flag"].AsString() : "",
                // Effective per-choice counter: the choice's own, or the fork default when it left it blank.
                ["cond_counter"] = edgeCounter != "" ? edgeCounter : forkCounter,
                // A choice only for players with a sequel that continues from where it leads, and how it shows
                // to one without (hidden, or locked with its author's line). GameLoop says which choices have
                // no such sequel; the fork screen reads these. See SERIES_DESIGN.md section 3.9.
                ["needs_sequel"] = e.ContainsKey("needs_sequel") && e["needs_sequel"].AsBool(),
                ["locked_without_sequel"] = e.ContainsKey("locked_without_sequel") && e["locked_without_sequel"].AsBool(),
                ["locked_line"] = e.ContainsKey("locked_line") ? e["locked_line"].AsString() : "",
                // Rounds distinct to this branch (longest path, stopping at the fork's convergence).
                // ForkScreen renders this as the "N ROUNDS" tag.
                ["round_count"] = LongestRoundPathBounded(to, convergence),
            });
        }
        return new Dictionary
        {
            ["title"] = data.ContainsKey("title") ? data["title"].AsString() : "",
            ["description"] = data.ContainsKey("description") ? data["description"].AsString() : "",
            ["resolution"] = data.ContainsKey("resolution") ? data["resolution"].AsString() : "choice",
            // Routes without showing itself — GameLoop resolves it on arrival instead of opening the
            // fork screen. Carried here because this dict is rebuilt field by field, so anything not
            // named is dropped.
            ["silent"] = data.ContainsKey("silent") && data["silent"].AsBool(),
            // A Random fork the player picks at after this many earlier visits (ForkResolver.choice_after_visits).
            ["choice_after_visits"] = data.ContainsKey("choice_after_visits") ? data["choice_after_visits"].AsInt32() : 0,
            ["cond_metric"] = data.ContainsKey("cond_metric") ? data["cond_metric"].AsString() : "score",
            ["cond_counter"] = data.ContainsKey("cond_counter") ? data["cond_counter"].AsString() : "",
            ["cond_decider"] = data.ContainsKey("cond_decider") ? data["cond_decider"].AsString() : "game",
            // When the game decides and several paths are met: "random" (any of them) or "highest".
            ["cond_pick"] = data.ContainsKey("cond_pick") ? data["cond_pick"].AsString() : "random",
            ["default_path"] = data.ContainsKey("default_path") ? data["default_path"].AsInt32() : 0,
            // Auto-advance fallback for choice/sacrifice forks; -1 = pick randomly among affordable.
            ["timeout_path"] = data.ContainsKey("timeout_path") ? data["timeout_path"].AsInt32() : -1,
            // Optional audio accent (resolved path) + its loop flag + linear 0–1 volume.
            ["audio"] = data.ContainsKey("audio") ? data["audio"].AsString() : "",
            ["audio_loop"] = data.ContainsKey("audio_loop") && data["audio_loop"].AsBool(),
            ["audio_volume"] = data.ContainsKey("audio_volume") ? data["audio_volume"].AsSingle() : 1.0,
            // Carried through so GameLoop._current_map_key can key the fork's map marker.
            ["after_order"] = data.ContainsKey("after_order") ? data["after_order"].AsInt32() : 0,
            // The setting this fork is staged in: its backdrop and its music. Ids only — the media
            // belongs to the journey's settings library, which the screen looks up for itself.
            ["setting"] = data.ContainsKey("setting") ? data["setting"].AsString() : "",
            ["setting_bg"] = data.ContainsKey("setting_bg") ? data["setting_bg"].AsString() : "",
            // Where the author put this fork's choices on that backdrop. Carried through wholesale —
            // the screen reads the slots, this only has to not drop them.
            ["layout"] = data.ContainsKey("layout") ? data["layout"] : new Dictionary(),
            // This fork's OWN backdrop and music, when it overrides the setting's.
            ["image"] = data.ContainsKey("image") ? data["image"].AsString() : "",
            ["image_fit"] = data.ContainsKey("image_fit") ? data["image_fit"].AsString() : "",
            ["bgm"] = data.ContainsKey("bgm") ? data["bgm"].AsString() : "",
            ["bgm_volume"] = data.ContainsKey("bgm_volume") ? data["bgm_volume"].AsSingle() : 0.6f,
            ["paths"] = paths,
        };
    }

    // Follows the current node's single out-edge (linear/round/shop/storyboard nodes).
    // Lands on "" (done) at an end. Fork nodes are advanced via ResolveFork, not here.
    public void Advance()
    {
        var edges = OutEdges(_currentId);
        _currentId = edges.Count > 0 ? edges[0].AsGodotDictionary()["to"].AsString() : "";
        EnterCurrent();
    }

    // Passes a Loop Start (GameLoop dispatches "loop_start" here): notes where this pass of the body begins,
    // which the loop's score rule adds up from, then moves on into the body.
    public void PassLoopStart()
    {
        var score = GetNodeOrNull<ScoreService>("/root/ScoreService");
        _loopPassFirstRound[_currentId] = score != null ? score.RoundsFinished : 0;
        Advance();
    }

    // One arrival at a Loop End: the End, the Loop Start it goes back to, and how many passes of the body
    // the run has now played.
    private readonly record struct LoopPass(string EndId, string StartId, int Passes);

    // Resolves a Loop End control node (GameLoop dispatches "loop_end" here): bump this loop's pass count, then
    // evaluate its exit rules under the combine mode. Exit → take the normal out-edge and forget the loop's
    // bookkeeping; keep looping → jump to `loop_to` (the body start). A missing loop_to exits (defensive; the
    // presave validator requires one). The save check only warns about a loop it cannot see an exit for, so
    // the loop's limit (LoopCap) is what guarantees the player gets out.
    public void ResolveLoop()
    {
        var node = NodeOf(_currentId);
        var data = node.ContainsKey("data") ? node["data"].AsGodotDictionary() : new Dictionary();
        var loopId = _currentId;

        _loopCounts.TryGetValue(loopId, out int passes);
        passes += 1;
        _loopCounts[loopId] = passes;

        var loopTo = data.ContainsKey("loop_to") ? data["loop_to"].AsString() : "";
        var pass = new LoopPass(loopId, loopTo, passes);
        if (loopTo != "" && _nodes.ContainsKey(loopTo) && !LoopExitReady(data, pass))
        {
            _currentId = loopTo;  // run the body again
        }
        else
        {
            ForgetLoop(pass);  // exiting — a later re-entry counts, draws and scores afresh
            var edges = OutEdges(loopId);
            _currentId = edges.Count > 0 ? edges[0].AsGodotDictionary()["to"].AsString() : "";
        }
        EnterCurrent();
    }

    private void ForgetLoop(LoopPass pass)
    {
        _loopCounts.Remove(pass.EndId);
        _loopPassFirstRound.Remove(pass.StartId);
        var drawnForThisLoop = _loopRolledCounts.Keys.Where(key => key.StartsWith(pass.EndId + "#")).ToList();
        foreach (var key in drawnForThisLoop)
            _loopRolledCounts.Remove(key);
    }

    // True when the loop is to be left on this pass: its exit rules are met under its combine mode ("all" =
    // AND, anything else = ANY/OR), or it has reached its limit. No rules ⇒ exit at once (the body plays once).
    private bool LoopExitReady(Dictionary data, LoopPass pass)
    {
        var rules = data.ContainsKey("loop_conditions") ? data["loop_conditions"].AsGodotArray() : new Array();
        if (rules.Count == 0 || LoopRulesMet(data, rules, pass))
            return true;
        int cap = LoopCap(data, rules);
        if (pass.Passes < cap)
            return false;
        // The limit is a safety net the player is never told about; this line is for an author testing.
        GD.Print($"[loop] {pass.EndId} left at its limit of {cap} passes: its exit rules were not met.");
        return true;
    }

    private bool LoopRulesMet(Dictionary data, Array rules, LoopPass pass)
    {
        bool all = data.ContainsKey("loop_combine") && data["loop_combine"].AsString() == "all";
        for (int ruleIndex = 0; ruleIndex < rules.Count; ruleIndex++)
        {
            bool met = LoopRuleMet(rules[ruleIndex].AsGodotDictionary(), ruleIndex, pass);
            if (all && !met)
                return false;  // ALL: one unmet ⇒ not ready
            if (!all && met)
                return true;   // ANY: one met ⇒ ready
        }
        return all;  // ALL: every one met ⇒ true; ANY: none met ⇒ false
    }

    // The most passes this loop may take: its own loop_cap, or the default when it names none. Never below a
    // number of loops one of its own rules asks for, so the limit cannot cut short a count the author wrote.
    // Mirrors LoopRules.cap_of.
    private static int LoopCap(Dictionary data, Array rules)
    {
        int cap = data.ContainsKey("loop_cap") ? System.Math.Max(1, data["loop_cap"].AsInt32()) : DefaultLoopCap;
        foreach (var ruleValue in rules)
        {
            var rule = ruleValue.AsGodotDictionary();
            switch (TextOf(rule, "kind"))
            {
                case "repeats":
                    cap = System.Math.Max(cap, NumberOf(rule, "count", 1));
                    break;
                case "repeats_range":
                    cap = System.Math.Max(cap, NumberOf(rule, "max", 1));
                    break;
            }
        }
        return cap;
    }

    // Whether one exit rule of a loop is met now. Mirrors LoopRules.rule_met, which the route audit plays by.
    //   repeats        after N loops
    //   repeats_range  after a number of loops drawn between min and max
    //   counter        a counter ≥ or ≤ a value
    //   flag           a flag is set, or (when: not_set) is not
    //   item           an item is held, or (when: gone) is no longer
    //   score          the rounds of this pass scored ≥ or ≤ a value
    //   coins          the coin balance is ≥ or ≤ a value
    private bool LoopRuleMet(Dictionary rule, int ruleIndex, LoopPass pass)
    {
        switch (TextOf(rule, "kind"))
        {
            case "repeats":
                return pass.Passes >= NumberOf(rule, "count", 1);
            case "repeats_range":
                return pass.Passes >= RolledLoopCount(rule, ruleIndex, pass);
            case "counter":
                return ReachesThreshold(CounterValue(TextOf(rule, "counter")), rule);
            case "flag":
                bool isSet = HasFlag(TextOf(rule, "flag"));
                return TextOf(rule, "when") == "not_set" ? !isSet : isSet;
            case "item":
                var inventory = GetNodeOrNull<InventoryService>("/root/InventoryService");
                bool isHeld = inventory != null && inventory.OwnsItem(TextOf(rule, "item"));
                return TextOf(rule, "when") == "gone" ? !isHeld : isHeld;
            case "score":
                return ReachesThreshold(ScoreOfThisPass(pass), rule);
            case "coins":
                var coins = GetNodeOrNull<CoinService>("/root/CoinService");
                return ReachesThreshold(coins != null ? coins.Balance : 0, rule);
        }
        return false;
    }

    // cmp "lte" = exit when the value has dropped to the threshold; the default "gte" = when it has climbed to it.
    private static bool ReachesThreshold(int value, Dictionary rule)
    {
        int threshold = NumberOf(rule, "threshold", 0);
        return TextOf(rule, "cmp") == "lte" ? value <= threshold : value >= threshold;
    }

    private int RolledLoopCount(Dictionary rule, int ruleIndex, LoopPass pass)
    {
        var key = RolledCountKey(pass.EndId, ruleIndex);
        if (_loopRolledCounts.TryGetValue(key, out int drawn))
            return drawn;
        int fewest = System.Math.Max(1, NumberOf(rule, "min", 1));
        int most = System.Math.Max(fewest, NumberOf(rule, "max", fewest));
        drawn = GD.RandRange(fewest, most);
        _loopRolledCounts[key] = drawn;
        return drawn;
    }

    private static string RolledCountKey(string loopEndId, int ruleIndex) => $"{loopEndId}#{ruleIndex}";

    // The points of every round finished since this pass of the body began. A run that never passed the Loop
    // Start (a test play begun inside the body) counts every round it has played.
    private int ScoreOfThisPass(LoopPass pass)
    {
        var score = GetNodeOrNull<ScoreService>("/root/ScoreService");
        if (score == null)
            return 0;
        _loopPassFirstRound.TryGetValue(pass.StartId, out int firstRoundOfThePass);
        return score.ScoreOfRoundsFrom(firstRoundOfThePass);
    }

    private static string TextOf(Dictionary source, string key) =>
        source.ContainsKey(key) ? source[key].AsString() : "";

    private static int NumberOf(Dictionary source, string key, int fallback) =>
        source.ContainsKey(key) ? source[key].AsInt32() : fallback;

    // Picks the fork's pathIndex-th out-edge and moves to its target. Out-of-range /
    // negative clamps to edge 0 (mirrors the old behaviour). No-op off a fork.
    // Mirrors JourneyData.fork_is_silent: the flag counts only on a fork that can route without the
    // player. Checked here as well as there so a hand-edited journey.json cannot hide a fork from the
    // run breakdown that the player was actually shown and actually picked.
    private static bool IsSilentFork(Dictionary data)
    {
        if (!(data.ContainsKey("silent") && data["silent"].AsBool())) return false;
        var resolution = data.ContainsKey("resolution") ? data["resolution"].AsString() : "choice";
        if (resolution == "random" || resolution == "sacrifice") return true;
        if (resolution != "conditional") return false;
        return (data.ContainsKey("cond_decider") ? data["cond_decider"].AsString() : "game") != "player";
    }


    public void ResolveFork(int pathIndex)
    {
        var node = NodeOf(_currentId);
        if (!(node.ContainsKey("type") && node["type"].AsString() == "fork"))
            return;

        var edges = OutEdges(_currentId);
        if (edges.Count == 0) { _currentId = ""; return; }
        if (pathIndex < 0 || pathIndex >= edges.Count)
            pathIndex = 0;

        var edge = edges[pathIndex].AsGodotDictionary();
        var data = node["data"].AsGodotDictionary();
        // A silent fork leaves no entry: the play log is what the end screen prints as the run
        // breakdown, and a fork header naming the path taken would announce the decision the player
        // was never shown. Its effects still apply below — only the telling is skipped.
        if (!IsSilentFork(data))
            _playLog.Add(new Dictionary
            {
                ["type"] = "fork_choice",
                ["fork_title"] = data.ContainsKey("title") ? data["title"].AsString() : "",
                ["path_name"] = edge.ContainsKey("name") ? edge["name"].AsString() : "Path " + (pathIndex + 1),
                ["path_index"] = pathIndex,
                ["depth"] = node.ContainsKey("depth") ? node["depth"].AsInt32() : 0,
            });

        ApplyFlags(edge);        // the chosen choice's set_flags / clear_flags ("you chose X")
        ApplyCounters(edge);     // …its set_counters ("+1 notch for that choice")
        ApplyItemRemovals(edge); // …and any remove_items ("that path costs you the key")
        _currentId = edge.ContainsKey("to") ? edge["to"].AsString() : "";
        _reachedChoice = _currentId == "" ? pathIndex : -1;
        EnterCurrent();
    }

    // The node the run is on, or once it is done the node it ended on: a finished run's `reached_node`,
    // which a sequel starts according to. "" only before any node was entered.
    public string ReachedNode => _currentId != "" ? _currentId : _lastEnteredId;

    // Which choice of the fork at ReachedNode ended the run, when it ended on a choice that leads nowhere;
    // -1 otherwise. Kept in a finished run so a sequel can one day start per choice.
    public int ReachedChoice => _currentId == "" ? _reachedChoice : -1;

    // The journey is done once the current id is the "" sentinel (or points nowhere).
    public bool IsSequenceDone() => _currentId == "" || !_nodes.ContainsKey(_currentId);

    // True when no out-edge leads to another node — i.e. the current node is a terminal
    // item, so the run should route to the end screen instead of advancing. Trailing
    // shops/storyboards still count as "more items" and keep this false (preserves the
    // old "no real items after" semantics, not a rounds-only check).
    public bool IsLastRound() =>
        !OutEdges(_currentId).Any(e => e.AsGodotDictionary()["to"].AsString() != "");

    // Trajectory-relative total: rounds entered before the current node + the longest
    // round path forward from it (DAG longest path). The denominator shifts as the player
    // picks shorter/longer forks — and the bar jumps forward on a skip.
    public int TotalRounds()
    {
        int currentIsRound = TypeOf(_currentId) == "round" ? 1 : 0;
        return (_roundsEntered - currentIsRound) + LongestRoundPath(_currentId);
    }

    // All round nodes' data (every node, not traversal-filtered). Kept for API parity;
    // no current GDScript consumer.
    public Array GetPlayedRounds()
    {
        var result = new Array();
        foreach (var keyVariant in _nodes.Keys)
        {
            var n = _nodes[keyVariant.AsString()].AsGodotDictionary();
            if (n.ContainsKey("type") && n["type"].AsString() == "round")
                result.Add(n["data"]);
        }
        return result;
    }

    // Longest count of round nodes from `fromId` to any end (inclusive of fromId if it is
    // a round). DAG → the memoised DFS terminates; `seen` backstops a malformed cycle.
    private int LongestRoundPath(string fromId) =>
        LongestRoundPathRec(fromId, new System.Collections.Generic.Dictionary<string, int>(), new HashSet<string>());

    private int LongestRoundPathRec(string id, System.Collections.Generic.Dictionary<string, int> memo, HashSet<string> seen)
    {
        if (id == "" || !_nodes.ContainsKey(id) || seen.Contains(id)) 
            return 0;

        if (memo.TryGetValue(id, out int cached)) 
            return cached;

        seen.Add(id);
        int here = TypeOf(id) == "round" ? 1 : 0;
        int best = 0;

        foreach (var e in OutEdges(id))
            best = System.Math.Max(best, LongestRoundPathRec(e.AsGodotDictionary()["to"].AsString(), memo, seen));

        seen.Remove(id);

        int total = here + best;
        memo[id] = total;
        return total;
    }

    // Nodes reachable from `fromId` (inclusive). DAG; the accumulator also backstops a malformed cycle.
    private HashSet<string> Reachable(string fromId)
    {
        var acc = new HashSet<string>();
        ReachableRec(fromId, acc);
        return acc;
    }

    private void ReachableRec(string id, HashSet<string> acc)
    {
        if (id == "" || !_nodes.ContainsKey(id) || acc.Contains(id))
            return;
        acc.Add(id);
        foreach (var e in OutEdges(id))
            ReachableRec(e.AsGodotDictionary()["to"].AsString(), acc);
    }

    // Where a fork's branches rejoin: nodes reachable from two or more of `branchTargets`. The shared tail
    // past these belongs to no single choice, so the per-branch count stops here.
    private HashSet<string> ForkConvergence(System.Collections.Generic.List<string> branchTargets)
    {
        var count = new System.Collections.Generic.Dictionary<string, int>();
        foreach (var t in branchTargets)
            foreach (var n in Reachable(t))
                count[n] = count.TryGetValue(n, out int c) ? c + 1 : 1;
        var conv = new HashSet<string>();
        foreach (var kv in count)
            if (kv.Value >= 2)
                conv.Add(kv.Key);
        return conv;
    }

    // Longest count of round nodes from `fromId`, STOPPING at any convergence node (shared tail excluded).
    private int LongestRoundPathBounded(string fromId, HashSet<string> stopAt) =>
        LongestRoundPathBoundedRec(fromId, stopAt, new System.Collections.Generic.Dictionary<string, int>(), new HashSet<string>());

    private int LongestRoundPathBoundedRec(
        string id, HashSet<string> stopAt, System.Collections.Generic.Dictionary<string, int> memo, HashSet<string> seen)
    {
        if (id == "" || !_nodes.ContainsKey(id) || seen.Contains(id) || stopAt.Contains(id))
            return 0;
        if (memo.TryGetValue(id, out int cached))
            return cached;

        seen.Add(id);
        int here = TypeOf(id) == "round" ? 1 : 0;
        int best = 0;
        foreach (var e in OutEdges(id))
            best = System.Math.Max(best, LongestRoundPathBoundedRec(e.AsGodotDictionary()["to"].AsString(), stopAt, memo, seen));
        seen.Remove(id);

        int total = here + best;
        memo[id] = total;
        return total;
    }

    // ---------------------------------------------------------------------------
    // Save / Resume
    // ---------------------------------------------------------------------------

    // GameState's slice of the save record: the current node id + rounds-entered count
    // (so the resumed run restores its progress number). CoinService / ScoreService /
    // GameLoop add their own portions.
    // What a round can change of the run's state, as it begins: flags, counters, the pool clips played and the
    // mini-game attempts. RESTART ROUND puts it back (GameLoop; DEVICE_REMEDIATION_DESIGN.md 4.1). The node,
    // the round count, loop counts and what was discovered are not changed by playing a round, so they are
    // not kept; nor is the assist mark, which stays once it was earned.
    public Dictionary CaptureRoundStart() => new Dictionary
    {
        ["flags"] = FlagsArray(),
        ["counters"] = CountersDict(),
        ["played_pool_clips"] = PlayedPoolClipsArray(),
        ["minigame_attempts"] = MiniGameAttemptsDict(),
    };

    public void RestoreRoundStart(Dictionary snapshot)
    {
        _flags.Clear();
        if (snapshot.ContainsKey("flags"))
            foreach (var flag in snapshot["flags"].AsGodotArray())
                _flags.Add(flag.AsString());
        _counters.Clear();
        if (snapshot.ContainsKey("counters"))
            foreach (var counter in snapshot["counters"].AsGodotDictionary())
                _counters[counter.Key.AsString()] = counter.Value.AsInt32();
        _playedPoolClips.Clear();
        if (snapshot.ContainsKey("played_pool_clips"))
            foreach (var clip in snapshot["played_pool_clips"].AsGodotArray())
                _playedPoolClips.Add(clip.AsString());
        _miniGameAttempts.Clear();
        if (snapshot.ContainsKey("minigame_attempts"))
            foreach (var attempt in snapshot["minigame_attempts"].AsGodotDictionary())
                _miniGameAttempts[attempt.Key.AsString()] = attempt.Value.AsInt32();
    }

    public Dictionary CaptureSaveData() => new Dictionary
    {
        ["current_node"] = _currentId,
        ["rounds_entered"] = _roundsEntered,
        ["flags"] = FlagsArray(),
        ["counters"] = CountersDict(),
        ["loop_iters"] = CountsDict(_loopCounts),
        ["loop_pass_rounds"] = CountsDict(_loopPassFirstRound),
        ["loop_rolls"] = CountsDict(_loopRolledCounts),
        ["discovered"] = DiscoveredNodes(),
        ["played_pool_clips"] = PlayedPoolClipsArray(),
        ["run_seed"] = _runSeed,
        ["minigame_attempts"] = MiniGameAttemptsDict(),
        ["minigame_assisted"] = _miniGameAssisted,
    };

    // A loop's bookkeeping ({id: int}) for the save record, so a resume mid-loop keeps its pass count, where
    // its pass began and the counts it drew.
    private static Dictionary CountsDict(System.Collections.Generic.Dictionary<string, int> counts)
    {
        var d = new Dictionary();
        foreach (var kv in counts)
            d[kv.Key] = kv.Value;
        return d;
    }

    private static void RestoreCounts(
        Dictionary saveData,
        string key,
        System.Collections.Generic.Dictionary<string, int> into
    )
    {
        if (!saveData.ContainsKey(key))
            return;
        var saved = saveData[key].AsGodotDictionary();
        foreach (var id in saved.Keys)
            if (id.AsString() != "")
                into[id.AsString()] = saved[id].AsInt32();
    }

    // The drawn no-repeat pool clips as a Godot Array (for the save record).
    private Array PlayedPoolClipsArray()
    {
        var a = new Array();
        foreach (var p in _playedPoolClips)
            a.Add(p);
        return a;
    }

    // The run's counters as a Godot Dictionary {name: int} — for the save record and the HUD.
    public Dictionary CountersDict()
    {
        var d = new Dictionary();
        foreach (var kv in _counters)
            d[kv.Key] = kv.Value;
        return d;
    }

    // The run's discovered node ids as a Godot Array — the save record above and GameLoop's map fog both
    // read it. Empty until the player has landed on at least the start node.
    public Array DiscoveredNodes()
    {
        var a = new Array();
        foreach (var d in _discovered) 
            a.Add(d);

        return a;
    }

    // The run's flags as a Godot Array (for the save record).
    private Array FlagsArray()
    {
        var a = new Array();
        foreach (var f in _flags) 
            a.Add(f);

        return a;
    }

    // Restores position from a save record. New saves carry current_node; a pre-graph
    // save (sequence_index, no current_node) or a node that no longer exists (journey
    // edited) falls back to the journey start — saves are single-use and short-lived, so
    // losing position across the format change is acceptable.
    public void LoadFromSave(Dictionary journeyData, Dictionary saveData)
    {
        Journey = journeyData;
        _nodes = journeyData.ContainsKey("nodes") ? journeyData["nodes"].AsGodotDictionary() : new Dictionary();
        _playLog.Clear();
        _flags.Clear();
        _counters.Clear();
        _loopCounts.Clear();
        _loopPassFirstRound.Clear();
        _loopRolledCounts.Clear();
        _discovered.Clear();
        _playedPoolClips.Clear();
        _miniGameAttempts.Clear();
        _miniGameAssisted = false;
        _runSeed = NewRunSeed();
        _lastEnteredId = "";
        _reachedChoice = -1;
        RebuildCounterBounds();
        // Starts first, so a counter DECLARED since this save was written begins where the author says
        // rather than at 0; the saved values then overlay whatever the run had actually reached.
        SeedCounterStarts();

        if (saveData.ContainsKey("current_node") && _nodes.ContainsKey(saveData["current_node"].AsString()))
        {
            _currentId = saveData["current_node"].AsString();
            _lastEnteredId = _currentId;  // the save's node was entered before the save was written
            _roundsEntered = saveData.ContainsKey("rounds_entered") ? saveData["rounds_entered"].AsInt32() : 0;
            // Restore the flags accumulated up to the save point (don't re-walk the journey).
            if (saveData.ContainsKey("flags"))
                foreach (var flag in saveData["flags"].AsGodotArray())
                {
                    var name = flag.AsString();
                    if (name != "") _flags.Add(name);
                }
            // Restore the counters accumulated up to the save point (same rationale as flags).
            if (saveData.ContainsKey("counters"))
            {
                var saved = saveData["counters"].AsGodotDictionary();
                foreach (var key in saved.Keys)
                {
                    var name = key.AsString();
                    // Clamped on the way in: the author may have tightened a bound since this save,
                    // and a restored run must obey the journey as it is now.
                    if (name != "") _counters[name] = ClampCounter(name, saved[key].AsInt32());
                }
            }
            // Restore each loop's bookkeeping so a resume mid-loop continues from the right pass, adds up the
            // same rounds and keeps the counts it drew. A save from before these were kept has only the first.
            RestoreCounts(saveData, "loop_iters", _loopCounts);
            RestoreCounts(saveData, "loop_pass_rounds", _loopPassFirstRound);
            RestoreCounts(saveData, "loop_rolls", _loopRolledCounts);
            // Restore the fog-of-war discovery set the same way (per-run, but persists across resume).
            if (saveData.ContainsKey("discovered"))
                foreach (var d in saveData["discovered"].AsGodotArray())
                {
                    var did = d.AsString();
                    if (did != "") _discovered.Add(did);
                }
            // Restore the no-repeat pool clips already drawn, so a pool after a checkpoint still skips them.
            if (saveData.ContainsKey("played_pool_clips"))
                foreach (var p in saveData["played_pool_clips"].AsGodotArray())
                {
                    var vp = p.AsString();
                    if (vp != "") _playedPoolClips.Add(vp);
                }
            // The run keeps its mini-game seed and attempt counts. A save from before mini-games has
            // neither, and keeps the fresh seed drawn above.
            if (saveData.ContainsKey("run_seed"))
                _runSeed = saveData["run_seed"].AsInt32();
            if (saveData.ContainsKey("minigame_assisted"))
                _miniGameAssisted = saveData["minigame_assisted"].AsBool();
            if (saveData.ContainsKey("minigame_attempts"))
            {
                var savedAttempts = saveData["minigame_attempts"].AsGodotDictionary();
                foreach (var key in savedAttempts.Keys)
                {
                    var place = key.AsString();
                    if (place != "") _miniGameAttempts[place] = savedAttempts[key].AsInt32();
                }
            }
        }
        else
        {
            _currentId = journeyData.ContainsKey("start") ? journeyData["start"].AsString() : "";
            _roundsEntered = 0;
            EnterCurrent();
        }
    }

    // Called by GameLoop after each round ends (before ScoreService.EndRound).
    // roundName / lengthMs are passed explicitly from GDScript to avoid C# key-lookup
    // mismatches on the Variant dict.
    // `restarts` is how often the round was played again from its start after a device dropped.
    public void LogRound(
        Dictionary roundData,
        string roundName,
        int lengthMs,
        bool skipped = false,
        int restarts = 0
    )
    {
        var node = NodeOf(_currentId);
        _playLog.Add(new Dictionary
        {
            ["type"] = "round",
            ["name"] = roundName,
            ["length_ms"] = lengthMs,
            ["data"] = roundData,
            ["depth"] = node.ContainsKey("depth") ? node["depth"].AsInt32() : 0,
            // A skipped round still occupies its place in the run — the end screen marks it
            // rather than hiding it, so the route stays honest about what was played.
            ["skipped"] = skipped,
            ["restarts"] = restarts,
        });
    }

    // Called by GameLoop when a mini-game node has been played out: the game and the tier it ended on.
    public void LogMiniGame(string gameName, string tierName)
    {
        var node = NodeOf(_currentId);
        _playLog.Add(new Dictionary
        {
            ["type"] = "minigame",
            ["name"] = gameName,
            ["tier"] = tierName,
            ["depth"] = node.ContainsKey("depth") ? node["depth"].AsInt32() : 0,
        });
    }

    // The play log for a save record, so a resumed run's end screen lists the whole run and not only
    // what was played after the resume. A round's entry is saved without its "data" (the whole round
    // definition): nothing reads it back, and it would bloat the save.
    public Array CapturePlayLog()
    {
        var saved = new Array();
        foreach (var entry in _playLog)
        {
            var copy = entry.Duplicate();
            copy.Remove("data");
            saved.Add(copy);
        }
        return saved;
    }

    // Puts back a play log captured by CapturePlayLog. Called after LoadFromSave, which clears the log.
    public void RestorePlayLog(Array savedLog)
    {
        _playLog.Clear();
        foreach (var entry in savedLog)
        {
            if (entry.VariantType != Variant.Type.Dictionary)
                continue;
            var logged = entry.AsGodotDictionary();
            if (logged.ContainsKey("type") && logged["type"].AsString() != "")
                _playLog.Add(logged);
        }
    }

    // Full chronological log of fork choices, rounds and mini-games played (for the end screen).
    public Array GetPlayLog()
    {
        var result = new Array();

        foreach (var entry in _playLog)
            result.Add(entry);

        return result;
    }
}
