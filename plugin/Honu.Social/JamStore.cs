using System;
using System.Collections.Generic;
using System.Linq;

namespace Honu.Social;

/// <summary>
/// Music jams (PRD MU-8), kept in memory: a jam is gone when the server
/// restarts, as when its host goes away. The host's device plays the sound
/// and is the truth for the queue: guests' adds and controls wait here as
/// commands until the host's next check-in picks them up.
/// </summary>
public sealed class JamStore
{
    /// <summary>A host not heard from for this long has gone away; the jam ends.</summary>
    public static readonly TimeSpan HostGone = TimeSpan.FromSeconds(60);

    private readonly object _lock = new();
    private readonly Func<DateTime> _now;
    private readonly Dictionary<Guid, Jam> _jams = new();

    /// <summary>Initializes a new instance of the <see cref="JamStore"/> class.</summary>
    /// <param name="now">The clock (tests set it).</param>
    public JamStore(Func<DateTime>? now = null) => _now = now ?? (() => DateTime.UtcNow);

    /// <summary>Starts a jam hosted by <paramref name="host"/> (ending any other of theirs).</summary>
    /// <returns>The new jam.</returns>
    public Jam Start(Guid host, string deviceId, bool guestsControl, JamState state)
    {
        lock (_lock)
        {
            Sweep();
            foreach (var j in _jams.Values.Where(j => j.Host == host).ToList())
            {
                _jams.Remove(j.Id);
            }

            Out(host);
            var jam = new Jam
            {
                Id = Guid.NewGuid(),
                Host = host,
                DeviceId = deviceId,
                GuestsControl = guestsControl,
                State = state,
                At = _now(),
                HostSeen = _now(),
            };
            _jams[jam.Id] = jam;
            return jam;
        }
    }

    /// <summary>The jam, if it's still on.</summary>
    /// <returns>The jam or null.</returns>
    public Jam? Get(Guid id)
    {
        lock (_lock)
        {
            Sweep();
            return _jams.GetValueOrDefault(id);
        }
    }

    /// <summary>The jams <paramref name="user"/> hosts, is in, or is invited to.</summary>
    /// <returns>Those jams.</returns>
    public List<Jam> Of(Guid user)
    {
        lock (_lock)
        {
            Sweep();
            return _jams.Values
                .Where(j => j.Host == user || j.Members.Contains(user) || j.Invited.Contains(user))
                .ToList();
        }
    }

    /// <summary>
    /// The host checks in: its queue, place and play state; commands up to
    /// <paramref name="ack"/> are done.
    /// </summary>
    /// <returns>The commands still to do, or null when it isn't their jam.</returns>
    public List<JamCommand>? HostState(Guid id, Guid host, JamState state, long ack)
    {
        lock (_lock)
        {
            Sweep();
            if (!_jams.TryGetValue(id, out var jam) || jam.Host != host)
            {
                return null;
            }

            jam.State = state;
            jam.At = _now();
            jam.HostSeen = _now();
            jam.Commands.RemoveAll(c => c.Seq <= ack);
            return jam.Commands.ToList();
        }
    }

    /// <summary>
    /// Joins the jam: anyone who knows its id (a Honu nearby heard it on the
    /// Wi-Fi, or the host invited them). Leaves any other jam.
    /// </summary>
    /// <returns>Whether the jam is on.</returns>
    public bool Join(Guid id, Guid user)
    {
        lock (_lock)
        {
            Sweep();
            if (!_jams.TryGetValue(id, out var jam))
            {
                return false;
            }

            if (jam.Host == user)
            {
                return true;
            }

            Out(user);
            jam.Members.Add(user);
            return true;
        }
    }

    /// <summary>Leaves the jam, or turns down its invite.</summary>
    public void Leave(Guid id, Guid user)
    {
        lock (_lock)
        {
            if (_jams.TryGetValue(id, out var jam))
            {
                jam.Members.Remove(user);
                jam.Invited.Remove(user);
            }
        }
    }

    /// <summary>The host invites someone (anyone online, PRD MU-8).</summary>
    /// <returns>Whether it's the host's jam.</returns>
    public bool Invite(Guid id, Guid host, Guid user)
    {
        lock (_lock)
        {
            if (!_jams.TryGetValue(id, out var jam) || jam.Host != host || user == host)
            {
                return false;
            }

            if (!jam.Members.Contains(user))
            {
                jam.Invited.Add(user);
            }

            return true;
        }
    }

    /// <summary>The host removes someone (in the jam or invited).</summary>
    /// <returns>Whether it's the host's jam.</returns>
    public bool Remove(Guid id, Guid host, Guid user)
    {
        lock (_lock)
        {
            if (!_jams.TryGetValue(id, out var jam) || jam.Host != host)
            {
                return false;
            }

            jam.Members.Remove(user);
            jam.Invited.Remove(user);
            return true;
        }
    }

    /// <summary>
    /// A command for the host's device: Add (songs, by anyone in the jam);
    /// PlayPause, Next, Previous, Move, Volume (only when the host lets
    /// guests control, PRD MU-8).
    /// </summary>
    /// <returns>Whether it was taken.</returns>
    public bool Command(Guid id, Guid user, JamCommand command)
    {
        lock (_lock)
        {
            Sweep();
            if (!_jams.TryGetValue(id, out var jam) || !jam.Members.Contains(user))
            {
                return false;
            }

            if (command.Kind != "Add" && !jam.GuestsControl)
            {
                return false;
            }

            if (command.Kind == "Add" && command.ItemIds.Length == 0)
            {
                return false;
            }

            command.Seq = ++jam.Seq;
            command.By = user;
            jam.Commands.Add(command);
            return true;
        }
    }

    /// <summary>The host ends the jam.</summary>
    public void End(Guid id, Guid host)
    {
        lock (_lock)
        {
            if (_jams.TryGetValue(id, out var jam) && jam.Host == host)
            {
                _jams.Remove(id);
            }
        }
    }

    // One jam at a time: joining or hosting leaves the others.
    private void Out(Guid user)
    {
        foreach (var j in _jams.Values)
        {
            j.Members.Remove(user);
            j.Invited.Remove(user);
        }
    }

    private void Sweep()
    {
        var now = _now();
        foreach (var j in _jams.Values.Where(j => now - j.HostSeen > HostGone).ToList())
        {
            _jams.Remove(j.Id);
        }
    }
}

/// <summary>A jam.</summary>
public sealed class Jam
{
    /// <summary>Gets or sets its id.</summary>
    public Guid Id { get; set; }

    /// <summary>Gets or sets the host's user id.</summary>
    public Guid Host { get; set; }

    /// <summary>Gets or sets the host's device (where the sound plays).</summary>
    public string DeviceId { get; set; } = string.Empty;

    /// <summary>Gets or sets a value indicating whether guests may skip, pause and reorder.</summary>
    public bool GuestsControl { get; set; }

    /// <summary>Gets the people who joined.</summary>
    public HashSet<Guid> Members { get; } = new();

    /// <summary>Gets the people invited who haven't joined yet.</summary>
    public HashSet<Guid> Invited { get; } = new();

    /// <summary>Gets or sets the host's queue and place.</summary>
    public JamState State { get; set; } = new();

    /// <summary>Gets or sets when the host last sent its state.</summary>
    public DateTime At { get; set; }

    /// <summary>Gets or sets when the host was last heard from.</summary>
    public DateTime HostSeen { get; set; }

    /// <summary>Gets the commands waiting for the host.</summary>
    public List<JamCommand> Commands { get; } = new();

    /// <summary>Gets or sets the last command's number.</summary>
    public long Seq { get; set; }
}

/// <summary>The host's queue, place and play state.</summary>
public sealed class JamState
{
    /// <summary>Gets or sets the queued songs, in order.</summary>
    public JamSong[] Items { get; set; } = Array.Empty<JamSong>();

    /// <summary>Gets or sets the playing song's place in <see cref="Items"/>.</summary>
    public int Index { get; set; }

    /// <summary>Gets or sets where in that song it was, in milliseconds.</summary>
    public long PositionMs { get; set; }

    /// <summary>Gets or sets a value indicating whether it's playing (not paused).</summary>
    public bool Playing { get; set; }

    /// <summary>Gets or sets the host's volume, 0 to 100 (null: not said).</summary>
    public int? Volume { get; set; }
}

/// <summary>A song in a jam's queue, and who added it (null: the host's own).</summary>
public sealed class JamSong
{
    /// <summary>Gets or sets the song's id.</summary>
    public string ItemId { get; set; } = string.Empty;

    /// <summary>Gets or sets who added it (null: the host).</summary>
    public Guid? AddedBy { get; set; }
}

/// <summary>Something a guest asks the host's device to do.</summary>
public sealed class JamCommand
{
    /// <summary>Gets or sets its number (set by the server).</summary>
    public long Seq { get; set; }

    /// <summary>Gets or sets who asked (set by the server).</summary>
    public Guid By { get; set; }

    /// <summary>Gets or sets Add, PlayPause, Next, Previous, Move or Volume.</summary>
    public string Kind { get; set; } = string.Empty;

    /// <summary>Gets or sets the songs to add (Add).</summary>
    public string[] ItemIds { get; set; } = Array.Empty<string>();

    /// <summary>Gets or sets the queue place to move from (Move).</summary>
    public int From { get; set; }

    /// <summary>Gets or sets the queue place to move to (Move).</summary>
    public int To { get; set; }

    /// <summary>Gets or sets the volume to set, 0 to 100 (Volume).</summary>
    public int Volume { get; set; }
}
