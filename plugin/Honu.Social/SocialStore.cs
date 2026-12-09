// The rules and what they need to remember: statuses, check-ins and a short
// log of what friends started watching. No Jellyfin types here, so the
// privacy rules can be tested on their own.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Honu.Social;

/// <summary>A status a user picks (PRD SO-3).</summary>
[JsonConverter(typeof(JsonStringEnumConverter<Status>))]
public enum Status
{
    /// <summary>Online (and Away by itself after 10 idle minutes).</summary>
    Online,

    /// <summary>Away, picked by hand.</summary>
    Away,

    /// <summary>Do not disturb: visible, but no requests or notices.</summary>
    Dnd,

    /// <summary>Appears offline and shares no activity.</summary>
    Invisible,
}

/// <summary>What kind of starting a log entry is.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<Kind>))]
public enum Kind
{
    /// <summary>A film or show (episodes are kept as their series).</summary>
    Watch,

    /// <summary>An album (songs are kept as their album).</summary>
    Listen,

    /// <summary>A book.</summary>
    Read,
}

/// <summary>A title someone started. Entries saved before kinds existed are films and shows.</summary>
public sealed record Watched(Guid UserId, Guid ItemId, DateTime At, Kind Kind = Kind.Watch);

/// <summary>
/// A star rating (1 to 10, as Jellyfin rates titles) and optional words on a film or show
/// (PRD SO-9). One per person per title; everyone on the server sees it.
/// </summary>
public sealed record Review(Guid UserId, Guid ItemId, double Stars, string? Text, DateTime At);

/// <summary>Statuses, check-ins and the watch log, kept in one JSON file.</summary>
public sealed class SocialStore
{
    /// <summary>A Honu app checks in every few seconds while open.</summary>
    public static readonly TimeSpan CheckInWindow = TimeSpan.FromSeconds(40);

    /// <summary>Any other Jellyfin app counts while used this recently.</summary>
    public static readonly TimeSpan SessionWindow = TimeSpan.FromMinutes(5);

    /// <summary>How long the watch log keeps entries.</summary>
    public static readonly TimeSpan LogAge = TimeSpan.FromDays(21);

    private const int LogMax = 1000;

    private readonly object _lock = new();
    private readonly string? _path;
    private readonly Func<DateTime> _now;
    private readonly Dictionary<Guid, (DateTime At, bool Idle, Guid? Reading)> _seen = new();
    private Saved _saved;

    /// <summary>Initializes a new instance of the <see cref="SocialStore"/> class.</summary>
    /// <param name="path">The JSON file (null: memory only, for tests).</param>
    /// <param name="now">The clock (UTC).</param>
    public SocialStore(string? path, Func<DateTime>? now = null)
    {
        _path = path;
        _now = now ?? (() => DateTime.UtcNow);
        _saved = Load(path);
    }

    /// <summary>The status <paramref name="user"/> picked.</summary>
    /// <param name="user">The user.</param>
    /// <returns>Online unless they picked something else.</returns>
    public Status StatusOf(Guid user)
    {
        lock (_lock)
        {
            return _saved.Statuses.GetValueOrDefault(user, Status.Online);
        }
    }

    /// <summary>Remembers the status <paramref name="user"/> picked.</summary>
    /// <param name="user">The user.</param>
    /// <param name="status">Their new status.</param>
    public void SetStatus(Guid user, Status status)
    {
        lock (_lock)
        {
            _saved.Statuses[user] = status;
            Save();
        }
    }

    /// <summary>A Honu app of <paramref name="user"/> is open.</summary>
    /// <param name="user">The user.</param>
    /// <param name="idle">No input for 10 minutes.</param>
    /// <param name="reading">The book open in Honu's reader, if one is.</param>
    public void CheckIn(Guid user, bool idle, Guid? reading = null)
    {
        bool opened;
        lock (_lock)
        {
            opened = reading != null
                && !(_seen.TryGetValue(user, out var was) && was.Reading == reading);
            _seen[user] = (_now(), idle, reading);
        }

        // A book just opened in Honu's reader: Recently read.
        if (opened)
        {
            Started(user, reading!.Value, Kind.Read);
        }
    }

    /// <summary>
    /// The book <paramref name="user"/> has open in Honu's reader (while it
    /// checks in). Reading is being active, however long a page takes.
    /// </summary>
    /// <param name="user">The user.</param>
    /// <returns>The book, or null.</returns>
    public Guid? ReadingOf(Guid user)
    {
        lock (_lock)
        {
            return _seen.TryGetValue(user, out var s) && _now() - s.At < CheckInWindow
                ? s.Reading
                : null;
        }
    }

    /// <summary>The Honu app of <paramref name="user"/> closed: no longer checked in.</summary>
    /// <param name="user">The user.</param>
    public void CheckOut(Guid user)
    {
        lock (_lock)
        {
            _seen.Remove(user);
        }
    }

    /// <summary>
    /// What others see of <paramref name="user"/>: "online", "away", "dnd" or
    /// "offline". Invisible is always "offline".
    /// </summary>
    /// <param name="user">The user.</param>
    /// <param name="lastSession">When they last used any Jellyfin app.</param>
    /// <param name="playing">Something is playing for them now.</param>
    /// <returns>The status to show.</returns>
    public string Shown(Guid user, DateTime? lastSession, bool playing)
    {
        var status = StatusOf(user);
        if (status == Status.Invisible)
        {
            return "offline";
        }

        bool idle;
        DateTime? checkedIn;
        lock (_lock)
        {
            var seen = _seen.TryGetValue(user, out var s) ? s : ((DateTime At, bool Idle, Guid? Reading)?)null;
            checkedIn = seen?.At;
            idle = seen?.Idle ?? false;
        }

        playing = playing || ReadingOf(user) != null;

        var now = _now();
        var online = playing
            || now - checkedIn < CheckInWindow
            || now - lastSession < SessionWindow;
        if (!online)
        {
            return "offline";
        }

        return status switch
        {
            Status.Dnd => "dnd",
            Status.Away => "away",
            _ => idle && !playing ? "away" : "online",
        };
    }

    /// <summary>
    /// <paramref name="user"/> started <paramref name="item"/>. Not kept while
    /// they're Invisible: it would show later otherwise.
    /// </summary>
    /// <param name="user">The user.</param>
    /// <param name="item">The film or series, album or book.</param>
    /// <param name="kind">Watched, listened to or read.</param>
    public void Started(Guid user, Guid item, Kind kind = Kind.Watch)
    {
        if (StatusOf(user) == Status.Invisible)
        {
            return;
        }

        lock (_lock)
        {
            var now = _now();
            _saved.Log.RemoveAll(w => (w.UserId == user && w.ItemId == item) || now - w.At > LogAge);
            _saved.Log.Add(new Watched(user, item, now, kind));
            if (_saved.Log.Count > LogMax)
            {
                _saved.Log.RemoveRange(0, _saved.Log.Count - LogMax);
            }

            Save();
        }
    }

    /// <summary>
    /// Titles others watched lately, newest first, with who watched them.
    /// Leaves out <paramref name="viewer"/> and anyone Invisible now.
    /// </summary>
    /// <param name="viewer">Who's asking.</param>
    /// <param name="canSee">Whether the viewer may see an item.</param>
    /// <param name="limit">At most this many titles.</param>
    /// <returns>Titles, each with its watchers and when last started.</returns>
    public IReadOnlyList<(Guid ItemId, Guid[] UserIds, DateTime At)> Recent(
        Guid viewer,
        Func<Guid, bool> canSee,
        int limit = 20)
    {
        List<Watched> log;
        lock (_lock)
        {
            log = _saved.Log.ToList();
        }

        var now = _now();
        return log
            .Where(w => w.UserId != viewer
                && w.Kind == Kind.Watch
                && now - w.At <= LogAge
                && StatusOf(w.UserId) != Status.Invisible)
            .GroupBy(w => w.ItemId)
            .Select(g => (
                ItemId: g.Key,
                UserIds: g.OrderByDescending(w => w.At).Select(w => w.UserId).ToArray(),
                At: g.Max(w => w.At)))
            .OrderByDescending(r => r.At)
            .Where(r => canSee(r.ItemId))
            .Take(limit)
            .ToList();
    }

    /// <summary>
    /// What <paramref name="user"/> started lately, newest first: nothing
    /// while they're Invisible.
    /// </summary>
    /// <param name="user">The friend.</param>
    /// <param name="canSee">Whether the asking user may see an item.</param>
    /// <param name="limit">At most this many.</param>
    /// <returns>Item ids.</returns>
    /// <param name="kind">Watched, listened to or read.</param>
    public IReadOnlyList<Guid> RecentOf(Guid user, Func<Guid, bool> canSee, Kind kind = Kind.Watch, int limit = 24)
    {
        if (StatusOf(user) == Status.Invisible)
        {
            return Array.Empty<Guid>();
        }

        List<Watched> log;
        lock (_lock)
        {
            log = _saved.Log.Where(w => w.UserId == user && w.Kind == kind).ToList();
        }

        var now = _now();
        return log
            .Where(w => now - w.At <= LogAge)
            .OrderByDescending(w => w.At)
            .Select(w => w.ItemId)
            .Where(canSee)
            .Take(limit)
            .ToList();
    }

    /// <summary>Longest review text (PRD SO-9b).</summary>
    public const int ReviewMax = 280;

    /// <summary>
    /// Saves <paramref name="user"/>'s review of <paramref name="item"/>,
    /// replacing their old one. Stars round to a whole number within 1–10;
    /// text is trimmed to <see cref="ReviewMax"/> (empty: none).
    /// </summary>
    /// <param name="user">The reviewer.</param>
    /// <param name="item">The film or show.</param>
    /// <param name="stars">1 to 10.</param>
    /// <param name="text">Optional words.</param>
    /// <returns>The review as saved.</returns>
    public Review SetReview(Guid user, Guid item, double stars, string? text)
    {
        var whole = Math.Clamp(Math.Round(stars, MidpointRounding.AwayFromZero), 1, 10);
        var words = text?.Trim();
        if (words?.Length > ReviewMax)
        {
            words = words[..ReviewMax];
        }

        var review = new Review(user, item, whole, string.IsNullOrEmpty(words) ? null : words, _now());
        lock (_lock)
        {
            _saved.Reviews.RemoveAll(r => r.UserId == user && r.ItemId == item);
            _saved.Reviews.Add(review);
            Save();
        }

        return review;
    }

    /// <summary>Deletes <paramref name="user"/>'s review of <paramref name="item"/>.</summary>
    /// <param name="user">The reviewer.</param>
    /// <param name="item">The film or show.</param>
    public void DeleteReview(Guid user, Guid item)
    {
        lock (_lock)
        {
            if (_saved.Reviews.RemoveAll(r => r.UserId == user && r.ItemId == item) > 0)
            {
                Save();
            }
        }
    }

    /// <summary>
    /// Reviews of <paramref name="item"/>: <paramref name="viewer"/>'s first,
    /// then everyone else's, newest first.
    /// </summary>
    /// <param name="item">The film or show.</param>
    /// <param name="viewer">Who's asking.</param>
    /// <returns>The reviews.</returns>
    public IReadOnlyList<Review> ReviewsOf(Guid item, Guid viewer)
    {
        lock (_lock)
        {
            return _saved.Reviews
                .Where(r => r.ItemId == item)
                .OrderByDescending(r => r.UserId == viewer)
                .ThenByDescending(r => r.At)
                .ToList();
        }
    }

    /// <summary>A user's own stars on titles, for their profile's posters.</summary>
    /// <param name="user">The reviewer.</param>
    /// <returns>Stars by item.</returns>
    public IReadOnlyDictionary<Guid, double> StarsBy(Guid user)
    {
        lock (_lock)
        {
            return _saved.Reviews
                .Where(r => r.UserId == user)
                .ToDictionary(r => r.ItemId, r => r.Stars);
        }
    }

    private static Saved Load(string? path)
    {
        try
        {
            if (path != null && File.Exists(path))
            {
                return JsonSerializer.Deserialize<Saved>(File.ReadAllText(path)) ?? new Saved();
            }
        }
        catch (JsonException)
        {
            // A damaged file starts over rather than stopping the plugin.
        }

        return new Saved();
    }

    private void Save()
    {
        if (_path == null)
        {
            return;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
        var tmp = _path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(_saved));
        File.Move(tmp, _path, overwrite: true);
    }

    private sealed class Saved
    {
        public Dictionary<Guid, Status> Statuses { get; set; } = new();

        public List<Watched> Log { get; set; } = new();

        public List<Review> Reviews { get; set; } = new();
    }
}
