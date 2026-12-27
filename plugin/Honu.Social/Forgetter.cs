using System.Threading.Tasks;
using Jellyfin.Data.Events.Users;
using MediaBrowser.Controller.Events;

namespace Honu.Social;

/// <summary>When an account is deleted, so is what Honu Social kept about it.</summary>
public sealed class Forgetter : IEventConsumer<UserDeletedEventArgs>
{
    private readonly SocialStore _store;
    private readonly QueueStore _queues;

    /// <summary>Initializes a new instance of the <see cref="Forgetter"/> class.</summary>
    /// <param name="store">Honu Social's store.</param>
    /// <param name="queues">Its music queues.</param>
    public Forgetter(SocialStore store, QueueStore queues)
    {
        _store = store;
        _queues = queues;
    }

    /// <inheritdoc />
    public Task OnEvent(UserDeletedEventArgs eventArgs)
    {
        _store.Forget(eventArgs.Argument.Id);
        _queues.Forget(eventArgs.Argument.Id);
        return Task.CompletedTask;
    }
}
