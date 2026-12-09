using System;
using System.Collections.Generic;
using System.Linq;

namespace Honu.Social;

/// <summary>
/// Watch parties (PRD SO-13, SO-14), kept in memory. Jellyfin's SyncPlay
/// keeps everyone's video in step; this holds the friendly part around it:
/// who hosts, who's invited, who's in, and the SyncPlay group to join.
/// Only the person watching starts one, and only by invite.
/// </summary>
public sealed class PartyStore
{
    /// <summary>A host not heard from for this long has gone away; the party ends.</summary>
    public static readonly TimeSpan HostGone = TimeSpan.FromSeconds(60);

    private readonly object _lock = new();
    private readonly Func<DateTime> _now;
    private readonly Dictionary<Guid, Party> _parties = new();

    /// <summary>Initializes a new instance of the <see cref="PartyStore"/> class.</summary>
    /// <param name="now">The clock (tests set it).</param>
    public PartyStore(Func<DateTime>? now = null) => _now = now ?? (() => DateTime.UtcNow);

    /// <summary>Starts a party for <paramref name="host"/>'s SyncPlay group (ending any other of theirs).</summary>
    /// <returns>The new party.</returns>
    public Party Start(Guid host, string groupId, string itemId)
    {
        lock (_lock)
        {
            Sweep();
            foreach (var p in _parties.Values.Where(p => p.Host == host).ToList())
            {
                _parties.Remove(p.Id);
            }

            Out(host);
            var party = new Party
            {
                Id = Guid.NewGuid(),
                Host = host,
                GroupId = groupId,
                ItemId = itemId,
                HostSeen = _now(),
            };
            _parties[party.Id] = party;
            return party;
        }
    }

    /// <summary>
    /// The parties <paramref name="user"/> hosts, is in, or is invited to. A
    /// host asking counts as their check-in.
    /// </summary>
    /// <returns>Those parties.</returns>
    public List<Party> Of(Guid user, string? itemId = null)
    {
        lock (_lock)
        {
            foreach (var p in _parties.Values.Where(p => p.Host == user))
            {
                p.HostSeen = _now();
                if (!string.IsNullOrEmpty(itemId))
                {
                    p.ItemId = itemId; // on to the next episode
                }
            }

            Sweep();
            return _parties.Values
                .Where(p => p.Host == user || p.Members.Contains(user) || p.Invited.Contains(user))
                .ToList();
        }
    }

    /// <summary>The host invites someone.</summary>
    /// <returns>Whether it's the host's party.</returns>
    public bool Invite(Guid id, Guid host, Guid user)
    {
        lock (_lock)
        {
            if (!_parties.TryGetValue(id, out var party) || party.Host != host || user == host)
            {
                return false;
            }

            if (!party.Members.Contains(user))
            {
                party.Invited.Add(user);
            }

            return true;
        }
    }

    /// <summary>An invited person joins (leaving any other party).</summary>
    /// <returns>The party, or null when they weren't invited or it's over.</returns>
    public Party? Join(Guid id, Guid user)
    {
        lock (_lock)
        {
            Sweep();
            if (!_parties.TryGetValue(id, out var party) || !party.Invited.Contains(user))
            {
                return null;
            }

            Out(user);
            party.Members.Add(user);
            return party;
        }
    }

    /// <summary>Leaves a party, or turns down its invite.</summary>
    public void Leave(Guid id, Guid user)
    {
        lock (_lock)
        {
            if (_parties.TryGetValue(id, out var party))
            {
                party.Members.Remove(user);
                party.Invited.Remove(user);
            }
        }
    }

    /// <summary>The host removes someone (in the party or invited).</summary>
    /// <returns>Whether it's the host's party.</returns>
    public bool Remove(Guid id, Guid host, Guid user)
    {
        lock (_lock)
        {
            if (!_parties.TryGetValue(id, out var party) || party.Host != host)
            {
                return false;
            }

            party.Members.Remove(user);
            party.Invited.Remove(user);
            return true;
        }
    }

    /// <summary>The host ends the party.</summary>
    public void End(Guid id, Guid host)
    {
        lock (_lock)
        {
            if (_parties.TryGetValue(id, out var party) && party.Host == host)
            {
                _parties.Remove(id);
            }
        }
    }

    // One party at a time: joining or hosting leaves the others.
    private void Out(Guid user)
    {
        foreach (var p in _parties.Values)
        {
            p.Members.Remove(user);
            p.Invited.Remove(user);
        }
    }

    private void Sweep()
    {
        var now = _now();
        foreach (var p in _parties.Values.Where(p => now - p.HostSeen > HostGone).ToList())
        {
            _parties.Remove(p.Id);
        }
    }
}

/// <summary>A watch party.</summary>
public sealed class Party
{
    /// <summary>Gets or sets its id.</summary>
    public Guid Id { get; set; }

    /// <summary>Gets or sets the host's user id.</summary>
    public Guid Host { get; set; }

    /// <summary>Gets or sets the SyncPlay group guests join.</summary>
    public string GroupId { get; set; } = string.Empty;

    /// <summary>Gets or sets what's playing (for the invite).</summary>
    public string ItemId { get; set; } = string.Empty;

    /// <summary>Gets the people who joined.</summary>
    public HashSet<Guid> Members { get; } = new();

    /// <summary>Gets the people invited who haven't joined yet.</summary>
    public HashSet<Guid> Invited { get; } = new();

    /// <summary>Gets or sets when the host was last heard from.</summary>
    public DateTime HostSeen { get; set; }
}
