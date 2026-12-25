using System;
using System.Collections.Generic;
using System.Linq;

namespace Honu.Social;

/// <summary>
/// Each person's devices' music queues, as Honu keeps them.
/// The server itself records a queue only when a song stops, so moving
/// music between devices read stale ones. Kept in memory: a restart
/// forgets them, and the devices share theirs again on the next change.
/// </summary>
public sealed class QueueStore
{
    /// <summary>Queues kept for each person: their latest devices.</summary>
    public const int DevicesMax = 20;

    /// <summary>Songs in one queue, or added to a jam at once.</summary>
    public const int SongsMax = 5000;

    private readonly object _lock = new();
    private readonly Dictionary<Guid, List<QueueBody>> _queues = new();

    /// <summary>Remembers a device's queue, in place of its last.</summary>
    /// <param name="user">Whose device.</param>
    /// <param name="queue">Its queue.</param>
    /// <returns>Whether it was kept (not too long).</returns>
    public bool Set(Guid user, QueueBody queue)
    {
        if (queue.ItemIds.Length > SongsMax)
        {
            return false;
        }

        lock (_lock)
        {
            var theirs = _queues.TryGetValue(user, out var q) ? q : _queues[user] = new();
            theirs.RemoveAll(x => x.DeviceId == queue.DeviceId);
            theirs.Add(queue);
            if (theirs.Count > DevicesMax)
            {
                theirs.RemoveAt(0); // the one unchanged for longest
            }

            return true;
        }
    }

    /// <summary>The queues of <paramref name="user"/>'s devices.</summary>
    /// <param name="user">Who.</param>
    /// <returns>One a device.</returns>
    public IReadOnlyList<QueueBody> Of(Guid user)
    {
        lock (_lock)
        {
            return _queues.TryGetValue(user, out var q) ? q.ToList() : new List<QueueBody>();
        }
    }
}
