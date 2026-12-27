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

/// <summary>A status a user picks.</summary>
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
/// A star rating (1 to 10, as Jellyfin rates titles) and optional words on a film or show.
/// One per person per title; everyone on the server sees it.
/// </summary>
public sealed record Review(Guid UserId, Guid ItemId, double Stars, string? Text, DateTime At);

/// <summary>
/// Someone reported <paramref name="About"/>: their review of
/// <paramref name="ItemId"/>, or (null) their name or picture.
/// </summary>
public sealed record Report(Guid By, Guid About, Guid? ItemId, DateTime At);

/// <summary>Statuses, check-ins and the watch log, kept in one JSON file.</summary>
public sealed class SocialStore
{
    /// <summary>A Honu app checks in every few seconds while open.</summary>
    public static readonly TimeSpan CheckInWindow = TimeSpan.FromSeconds(40);

    /// <summary>Any other Jellyfin app counts while used this recently.</summary>
    public static readonly TimeSpan SessionWindow = TimeSpan.FromMinutes(5);

    /// <summary>How long the watch log keeps entries.</summary>
    public static readonly TimeSpan LogAge = TimeSpan.FromDays(21);

    /// <summary>Entries the watch log keeps for each person.</summary>
    public const int LogMax = 200;

    private readonly object _lock = new();
    private readonly string? _path;
    private readonly Func<DateTime> _now;

    // Each person's open Honus, by device: a TV left on Home and a book open
    // on a Mac are two check-ins, not one that keeps changing.
    private readonly Dictionary<Guid, Dictionary<string, (DateTime At, bool Idle, Guid? Reading)>> _seen = new();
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
            if (_saved.Statuses.TryGetValue(user, out var was) && was == status)
            {
                return;
            }

            _saved.Statuses[user] = status;
            Save();
        }
    }

    /// <summary>A Honu app of <paramref name="user"/> is open.</summary>
    /// <param name="user">The user.</param>
    /// <param name="idle">No input for 10 minutes.</param>
    /// <param name="reading">The book open in Honu's reader, if one is.</param>
    /// <param name="device">Which of their devices.</param>
    public void CheckIn(Guid user, bool idle, Guid? reading = null, string device = "")
    {
        if (device.Length > QueueStore.DeviceIdMax)
        {
            device = device[..QueueStore.DeviceIdMax];
        }

        bool opened;
        lock (_lock)
        {
            if (_saved.Opened!.Add(user))
            {
                Save();
            }

            var devices = _seen.TryGetValue(user, out var d) ? d : _seen[user] = new();
            opened = reading != null
                && !(devices.TryGetValue(device, out var was) && was.Reading == reading);
            foreach (var gone in devices.Where(s => _now() - s.Value.At >= CheckInWindow).Select(s => s.Key).ToList())
            {
                devices.Remove(gone);
            }

            if (devices.Count >= QueueStore.DevicesMax && !devices.ContainsKey(device))
            {
                devices.Remove(devices.MinBy(s => s.Value.At).Key);
            }

            devices[device] = (_now(), idle, reading);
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
            return Open(user).Where(s => s.Reading != null).OrderByDescending(s => s.At).FirstOrDefault().Reading;
        }
    }

    // Their Honus open now (inside the lock).
    private List<(DateTime At, bool Idle, Guid? Reading)> Open(Guid user) =>
        _seen.TryGetValue(user, out var devices)
            ? devices.Values.Where(s => _now() - s.At < CheckInWindow).ToList()
            : new();

    /// <summary>A Honu app of <paramref name="user"/> closed: no longer checked in there.</summary>
    /// <param name="user">The user.</param>
    /// <param name="device">Which of their devices.</param>
    public void CheckOut(Guid user, string device = "")
    {
        lock (_lock)
        {
            if (_seen.TryGetValue(user, out var devices))
            {
                devices.Remove(device);
            }
        }
    }

    /// <summary>
    /// Whether others see nothing of <paramref name="user"/>: they're
    /// Invisible, or have never opened Honu (they may not know of it, so
    /// what they do in other Jellyfin apps stays theirs).
    /// </summary>
    /// <param name="user">The user.</param>
    /// <returns>Whether to share nothing.</returns>
    public bool Hidden(Guid user)
    {
        lock (_lock)
        {
            return !_saved.Opened!.Contains(user) || StatusOf(user) == Status.Invisible;
        }
    }

    /// <summary>
    /// What others see of <paramref name="user"/>: "online", "away", "dnd" or
    /// "offline". Anyone <see cref="Hidden"/> is always "offline".
    /// </summary>
    /// <param name="user">The user.</param>
    /// <param name="lastSession">When they last used any Jellyfin app.</param>
    /// <param name="playing">Something is playing for them now.</param>
    /// <returns>The status to show.</returns>
    public string Shown(Guid user, DateTime? lastSession, bool playing)
    {
        if (Hidden(user))
        {
            return "offline";
        }

        var status = StatusOf(user);
        bool idle, open;
        lock (_lock)
        {
            // Active on any device is active.
            var honus = Open(user);
            open = honus.Count > 0;
            idle = open && honus.All(s => s.Idle);
        }

        playing = playing || ReadingOf(user) != null;

        var now = _now();
        var online = playing
            || open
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
    /// they're <see cref="Hidden"/>: it would show later otherwise.
    /// </summary>
    /// <param name="user">The user.</param>
    /// <param name="item">The film or series, album or book.</param>
    /// <param name="kind">Watched, listened to or read.</param>
    public void Started(Guid user, Guid item, Kind kind = Kind.Watch)
    {
        if (Hidden(user))
        {
            return;
        }

        lock (_lock)
        {
            var now = _now();
            _saved.Log.RemoveAll(w => (w.UserId == user && w.ItemId == item) || now - w.At > LogAge);
            _saved.Log.Add(new Watched(user, item, now, kind));
            // Each person's own oldest go: nobody can push out the others'.
            var extra = _saved.Log.Count(w => w.UserId == user) - LogMax;
            _saved.Log.RemoveAll(w => w.UserId == user && extra-- > 0);

            Save();
        }
    }

    /// <summary>
    /// Titles others watched lately, newest first, with who watched them.
    /// Leaves out <paramref name="viewer"/> and anyone <see cref="Hidden"/> now.
    /// </summary>
    /// <param name="viewer">Who's asking.</param>
    /// <param name="canSee">Whether the viewer may see an item.</param>
    /// <param name="counts">Whether someone is still a friend (their account isn't gone or disabled).</param>
    /// <param name="limit">At most this many titles.</param>
    /// <returns>Titles, each with its watchers and when last started.</returns>
    public IReadOnlyList<(Guid ItemId, Guid[] UserIds, DateTime At)> Recent(
        Guid viewer,
        Func<Guid, bool> canSee,
        Func<Guid, bool>? counts = null,
        int limit = 20)
    {
        List<Watched> log;
        lock (_lock)
        {
            log = _saved.Log.ToList();
        }

        var gone = log.Select(w => w.UserId).Distinct().Where(u => counts?.Invoke(u) == false).ToHashSet();
        var now = _now();
        return log
            .Where(w => w.UserId != viewer
                && w.Kind == Kind.Watch
                && now - w.At <= LogAge
                && !gone.Contains(w.UserId)
                && !Hidden(w.UserId))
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
    /// while they're <see cref="Hidden"/>.
    /// </summary>
    /// <param name="user">The friend.</param>
    /// <param name="canSee">Whether the asking user may see an item.</param>
    /// <param name="limit">At most this many.</param>
    /// <returns>Item ids.</returns>
    /// <param name="kind">Watched, listened to or read.</param>
    public IReadOnlyList<Guid> RecentOf(Guid user, Func<Guid, bool> canSee, Kind kind = Kind.Watch, int limit = 24)
    {
        if (Hidden(user))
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

    /// <summary>Longest review text.</summary>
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
        // One that isn't a number can't be written, and nothing after it saves.
        var whole = double.IsNaN(stars) ? 1 : Math.Clamp(Math.Round(stars, MidpointRounding.AwayFromZero), 1, 10);
        var words = text?.Trim();
        if (words?.Length > ReviewMax)
        {
            // Not through the middle of an emoji.
            words = words[..(char.IsHighSurrogate(words[ReviewMax - 1]) ? ReviewMax - 1 : ReviewMax)];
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
    /// then everyone else's, newest first. Leaves out anyone
    /// <see cref="Apart"/>, and a review the viewer reported (until it's
    /// written anew).
    /// </summary>
    /// <param name="item">The film or show.</param>
    /// <param name="viewer">Who's asking.</param>
    /// <param name="admin">They run the server: only whom they blocked themselves is left out, so blocking them hides nothing they'd delete.</param>
    /// <returns>The reviews.</returns>
    public IReadOnlyList<Review> ReviewsOf(Guid item, Guid viewer, bool admin = false)
    {
        lock (_lock)
        {
            return _saved.Reviews
                .Where(r => r.ItemId == item && !(admin ? BlockedBy(viewer).Contains(r.UserId) : Apart(viewer, r.UserId)))
                .Where(r => admin || !_saved.Reports.Any(p => p.By == viewer && p.About == r.UserId && p.ItemId == item && p.At >= r.At))
                .OrderByDescending(r => r.UserId == viewer)
                .ThenByDescending(r => r.At)
                .ToList();
        }
    }

    /// <summary><paramref name="user"/> blocks <paramref name="other"/>, or stops.</summary>
    /// <param name="user">Who blocks.</param>
    /// <param name="other">Whom.</param>
    /// <param name="on">Block, or unblock.</param>
    public void Block(Guid user, Guid other, bool on)
    {
        lock (_lock)
        {
            if (!_saved.Blocks.TryGetValue(user, out var blocked))
            {
                blocked = _saved.Blocks[user] = new();
            }

            if (on ? blocked.Add(other) : blocked.Remove(other))
            {
                Save();
            }
        }
    }

    /// <summary>Whom <paramref name="user"/> blocked.</summary>
    /// <param name="user">The user.</param>
    /// <returns>Their ids.</returns>
    public IReadOnlyList<Guid> BlockedBy(Guid user)
    {
        lock (_lock)
        {
            return _saved.Blocks.TryGetValue(user, out var blocked) ? blocked.ToList() : Array.Empty<Guid>();
        }
    }

    /// <summary>Whether either blocked the other: neither sees anything of the other.</summary>
    /// <param name="a">One.</param>
    /// <param name="b">The other.</param>
    /// <returns>Whether to keep them apart.</returns>
    public bool Apart(Guid a, Guid b)
    {
        lock (_lock)
        {
            return (_saved.Blocks.TryGetValue(a, out var by) && by.Contains(b))
                || (_saved.Blocks.TryGetValue(b, out by) && by.Contains(a));
        }
    }

    /// <summary>How many of one person's reports reach the admin in a day: two accounts together could make any number, one rewriting reviews for the other to report.</summary>
    public const int AlertsMax = 20;

    private readonly Dictionary<Guid, List<DateTime>> _alerts = new();

    /// <summary>Whether <paramref name="by"/> has made all the reports they may today.</summary>
    /// <param name="by">Who reports.</param>
    /// <returns>Whether another is too many.</returns>
    public bool AlertsFull(Guid by)
    {
        lock (_lock)
        {
            return _alerts.TryGetValue(by, out var told) && told.Count(at => _now() - at < TimeSpan.FromDays(1)) >= AlertsMax;
        }
    }

    /// <summary>Remembers a report, so what it's about is hidden from whoever made it.</summary>
    /// <param name="by">Who reports.</param>
    /// <param name="about">Whom.</param>
    /// <param name="item">The film or show their review is on; null: the person.</param>
    /// <returns>False when there's no such review, or they reported it already: nobody can flood the admin.</returns>
    public bool AddReport(Guid by, Guid about, Guid? item)
    {
        lock (_lock)
        {
            var written = _saved.Reviews.FirstOrDefault(r => r.UserId == about && r.ItemId == item)?.At;
            if (item != null && written == null)
            {
                return false; // no such review
            }

            if (_saved.Reports.Any(p => p.By == by && p.About == about && p.ItemId == item && !(p.At < written)))
            {
                return false;
            }

            _saved.Reports.RemoveAll(p => p.By == by && p.About == about && p.ItemId == item);
            if (!_alerts.TryGetValue(by, out var told))
            {
                told = _alerts[by] = new();
            }

            told.RemoveAll(at => _now() - at >= TimeSpan.FromDays(1));
            told.Add(_now());
            _saved.Reports.Add(new Report(by, about, item, _now()));
            Save();
            return true;
        }
    }

    /// <summary>Drops everything kept about someone whose account is gone.</summary>
    /// <param name="user">Who.</param>
    public void Forget(Guid user)
    {
        lock (_lock)
        {
            _saved.Statuses.Remove(user);
            _saved.Opened!.Remove(user);
            _saved.Log.RemoveAll(w => w.UserId == user);
            _saved.Reviews.RemoveAll(r => r.UserId == user);
            _alerts.Remove(user);
            _saved.Reports.RemoveAll(r => r.By == user || r.About == user);
            _saved.Blocks.Remove(user);
            foreach (var blocked in _saved.Blocks.Values)
            {
                blocked.Remove(user);
            }

            Save();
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
        var saved = Read(path);
        // A file from before this was kept: who surely used Honu then. The
        // rest count again from their next check-in.
        saved.Opened ??= saved.Statuses.Keys.Concat(saved.Reviews.Select(r => r.UserId)).ToHashSet();
        return saved;
    }

    private static Saved Read(string? path)
    {
        try
        {
            if (path != null && File.Exists(path))
            {
                return JsonSerializer.Deserialize<Saved>(File.ReadAllText(path)) ?? new Saved();
            }
        }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            // A damaged or unreadable file starts over rather than stopping
            // the server, but is kept aside: people wrote those reviews.
            KeepAside(path!);
        }

        return new Saved();
    }

    private static void KeepAside(string path)
    {
        try
        {
            File.Move(path, $"{path}.damaged-{DateTime.UtcNow:yyyyMMddHHmmss}", overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // Nothing more to do: the server starts either way.
        }
    }

    private void Save()
    {
        if (_path == null)
        {
            return;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
        var tmp = _path + ".tmp";
        using (var file = File.Create(tmp))
        {
            JsonSerializer.Serialize(file, _saved);
            file.Flush(flushToDisk: true); // a power cut can't leave it empty
        }

        File.Move(tmp, _path, overwrite: true);
    }

    private sealed class Saved
    {
        public Dictionary<Guid, Status> Statuses { get; set; } = new();

        /// <summary>Gets or sets who has opened Honu at least once.</summary>
        public HashSet<Guid>? Opened { get; set; }

        public List<Watched> Log { get; set; } = new();

        public List<Review> Reviews { get; set; } = new();

        /// <summary>Gets or sets whom each person blocked.</summary>
        public Dictionary<Guid, HashSet<Guid>> Blocks { get; set; } = new();

        public List<Report> Reports { get; set; } = new();
    }
}
