using Godot;
using System;
using System.Collections.Generic;
using System.Linq;

// Tracks stroke-based scoring across rounds. Designed to be called from
// FunscriptPlayer on every dispatched stroke. Item-based modifiers set
// SetMultiplier() for the duration of the effect and clear it afterward.
public partial class ScoreService : Node
{
    [Signal] public delegate void ScoreChangedEventHandler(int totalScore);

    // Bucket thresholds (inclusive upper bound, 0–100 position delta)
    private const int SmallMax = 20;
    private const int MediumMax = 70;

    private const int SmallPts = 1;
    private const int MediumPts = 3;
    private const int LargePts = 5;

    private struct RoundData
    {
        public int Score;
        public int SmallStrokes;
        public int MediumStrokes;
        public int LargeStrokes;
        public int ActionCount;
    }

    private List<RoundData> _rounds = new();
    private RoundData _current;
    private double _multiplier = 1.0;

    public override void _Ready()
    {
        var inv = GetNode<InventoryService>("/root/InventoryService");
        inv.ActiveEffectsChanged += _SyncMultiplier;
    }

    // Recompute the score multiplier from active score_multiplier effects.
    // Called whenever the active-effect list changes so the multiplier is always
    // current without polling every frame.
    private void _SyncMultiplier()
    {
        var inventory = GetNode<InventoryService>("/root/InventoryService");
        double multiplier = 1.0;
        foreach (var effectVariant in inventory.GetActiveEffects())
        {
            var effect = effectVariant.AsGodotDictionary();
            if (effect.ContainsKey("kind") && effect["kind"].AsString() == "score_multiplier" && effect.ContainsKey("factor"))
                multiplier *= effect["factor"].AsDouble();
        }
        SetMultiplier(multiplier);
    }

    // The round IN PROGRESS, for the boss encounter's conditions. Deliberately separate from the
    // Total* properties: a fork asking "are they struggling?" means struggling in THIS fight, and a
    // running total that carries every earlier round would answer a different question entirely.
    // The scoring thresholds, exposed so the encounter editor can work out what a full pass of a round
    // is worth WITHOUT retyping them. A second copy in GDScript would drift silently the first time
    // scoring was retuned, and the number an author tunes their boss against would quietly go wrong.
    public int SmallStrokeMax => SmallMax;
    public int MediumStrokeMax => MediumMax;
    public int SmallStrokePoints => SmallPts;
    public int MediumStrokePoints => MediumPts;
    public int LargeStrokePoints => LargePts;

    public int CurrentRoundScore => _current.Score;
    public int CurrentRoundSmallStrokes => _current.SmallStrokes;
    public int CurrentRoundMediumStrokes => _current.MediumStrokes;
    public int CurrentRoundLargeStrokes => _current.LargeStrokes;
    public int CurrentRoundStrokes =>
        _current.SmallStrokes + _current.MediumStrokes + _current.LargeStrokes;

    public int TotalScore => _rounds.Sum(r => r.Score) + _current.Score + _bonusScore;

    // Score earned OUTSIDE a round — a mini-game tier that awards journey score. Kept apart from the
    // rounds so it counts toward the total without becoming anyone's "last round score", which is what a
    // score-gated fork reads. Folded into the saved total like everything else.
    private int _bonusScore = 0;

    public int BonusScore => _bonusScore;

    // RESTART ROUND: bonus score earned in the round being played again (a quick-time event's tier) is taken
    // back, to what it was as the round began.
    public void RestoreBonusScore(int points)
    {
        _bonusScore = Math.Max(0, points);
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    public void AddBonusScore(int points)
    {
        if (points <= 0)
            return;
        _bonusScore += points;
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }
    // Score of the most recently completed round (0 before any round ends). Used
    // by score-based Conditional forks.
    public int LastRoundScore => _rounds.Count > 0 ? _rounds[^1].Score : 0;

    // Rounds finished so far this run. A loop notes it as a pass of its body begins (GameState.PassLoopStart).
    public int RoundsFinished => _rounds.Count;

    // The points of every round finished from the `firstRound`-th on (counted from 0): what a loop's score
    // rule reads as the score of one pass of its body. Bonus score belongs to no round and is left out, as
    // it is from LastRoundScore.
    public int ScoreOfRoundsFrom(int firstRound) =>
        _rounds.Skip(Math.Max(0, firstRound)).Sum(round => round.Score);
    public int TotalStrokes => _rounds.Sum(r => r.SmallStrokes + r.MediumStrokes + r.LargeStrokes)
                             + _current.SmallStrokes + _current.MediumStrokes + _current.LargeStrokes
                             + _carriedStrokes;

    // Strokes restored from a record that holds totals only (see LoadFromSave): counted in the total,
    // belonging to no round.
    private int _carriedStrokes = 0;

    public void Reset()
    {
        _rounds.Clear();
        _current = default;
        _bonusScore = 0;
        _carriedStrokes = 0;
        _multiplier = 1.0;
        EmitSignal(SignalName.ScoreChanged, 0);
    }

    public void StartRound()
    {
        _current = default;
    }

    public void EndRound()
    {
        _rounds.Add(_current);
        _current = default;
    }

    // Ends the round WITHOUT banking it: a skipped round scores nothing, so the partial score
    // accrued before the skip is thrown away rather than added to the run. LastRoundScore keeps
    // reporting the previous completed round, which is what score-based forks should read.
    public void DiscardRound()
    {
        _current = default;
    }

    public void SetMultiplier(double multiplier) => _multiplier = multiplier;

    // Test-play helper: injects a synthetic completed round with the given score
    // so score-based Conditional forks can be exercised from a chosen starting
    // point (LastRoundScore then returns this value). Not used in normal play.
    public void SeedLastRoundScore(int score)
    {
        _rounds.Add(new RoundData { Score = score });
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    // Save/resume bridge. Captures the totals and every finished round, so a resumed run shows the same
    // numbers and the same per-round list on the end screen. A round in progress is not kept as a round:
    // the player replays it from its start on resume.
    //
    // Keys: score, strokes (the totals, which older code reads), rounds (GetRoundBreakdowns),
    // bonus, carried_strokes.
    public Godot.Collections.Dictionary CaptureSaveData()
    {
        return new Godot.Collections.Dictionary
        {
            ["score"] = TotalScore,
            ["strokes"] = TotalStrokes,
            ["rounds"] = GetRoundBreakdowns(),
            ["bonus"] = _bonusScore,
            ["carried_strokes"] = _carriedStrokes,
        };
    }

    // Restores what CaptureSaveData captured; the next StartRound() / EndRound() cycle adds on top.
    //
    // A record with no "rounds" (a save from before rounds were kept, or a finished run carried into
    // another journey) holds totals only. Those are restored as totals, not as a made-up round: a
    // made-up round would shift the end screen's per-round list by one and be read as the "last round
    // score" by a score-gated fork.
    public void LoadFromSave(Godot.Collections.Dictionary saveData)
    {
        _rounds.Clear();
        _current = default;
        _multiplier = 1.0;
        bool hasRounds = saveData.ContainsKey("rounds")
            && saveData["rounds"].VariantType == Variant.Type.Array;
        if (hasRounds)
        {
            foreach (var savedRound in saveData["rounds"].AsGodotArray())
            {
                if (savedRound.VariantType != Variant.Type.Dictionary)
                    continue;
                var round = savedRound.AsGodotDictionary();
                _rounds.Add(new RoundData
                {
                    Score = _SavedCount(round, "score"),
                    SmallStrokes = _SavedCount(round, "small"),
                    MediumStrokes = _SavedCount(round, "medium"),
                    LargeStrokes = _SavedCount(round, "large"),
                    ActionCount = _SavedCount(round, "actions"),
                });
            }
            _bonusScore = _SavedCount(saveData, "bonus");
            _carriedStrokes = _SavedCount(saveData, "carried_strokes");
        }
        else
        {
            _bonusScore = _SavedCount(saveData, "score");
            _carriedStrokes = _SavedCount(saveData, "strokes");
        }
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    // A count from a save record: 0 when absent, never negative. A record read from JSON holds floats.
    private static int _SavedCount(Godot.Collections.Dictionary record, string key)
    {
        return record.ContainsKey(key) ? Math.Max(0, record[key].AsInt32()) : 0;
    }

    public void SetRoundActions(int count) => _current.ActionCount = count;

    public void AddStroke(int amplitude)
    {
        int basePoints = amplitude switch
        {
            <= SmallMax => SmallPts,
            <= MediumMax => MediumPts,
            _ => LargePts,
        };

        int points = (int)Math.Max(1, Math.Round(basePoints * _multiplier));
        _current.Score += points;

        if (amplitude <= SmallMax)
            _current.SmallStrokes++;
        else if (amplitude <= MediumMax)
            _current.MediumStrokes++;
        else
            _current.LargeStrokes++;

        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    // Docks points from the current round's score (pause penalty). Clamped at 0 so
    // a penalty can never eat into previously banked rounds. Emits ScoreChanged so
    // the HUD reflects the drain live.
    // Awards points outright, outside the stroke model. The mirror of PenalizeScore, and used for the
    // same reason: something happened that the funscript did not do. An item that damages the boss adds
    // score here, and the round's damage accumulator picks the delta up on the next frame and scales it
    // by whatever stance she is in — so a thrown punch lands, glances off a guard, or does nothing at
    // all through an attack, without this needing to know any of that.
    public void AddScore(int points)
    {
        if (points <= 0)
            return;
        _current.Score += points;
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    public void PenalizeScore(int points)
    {
        if (points <= 0)
            return;
        _current.Score = Math.Max(0, _current.Score - points);
        EmitSignal(SignalName.ScoreChanged, TotalScore);
    }

    // Returns completed rounds only (not the current in-progress round).
    // Each Dictionary has keys: score, small, medium, large (all int).
    public Godot.Collections.Array<Godot.Collections.Dictionary> GetRoundBreakdowns()
    {
        var breakdowns = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        foreach (var round in _rounds)
        {
            var breakdown = new Godot.Collections.Dictionary
            {
                ["score"] = round.Score,
                ["small"] = round.SmallStrokes,
                ["medium"] = round.MediumStrokes,
                ["large"] = round.LargeStrokes,
                ["actions"] = round.ActionCount,
            };
            breakdowns.Add(breakdown);
        }
        return breakdowns;
    }
}
