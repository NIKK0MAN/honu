using System;
using System.Threading;
using System.Threading.Tasks;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.Audio;
using MediaBrowser.Controller.Entities.Movies;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
using Microsoft.Extensions.Hosting;

namespace Honu.Social;

/// <summary>
/// Logs what people start: films and shows (Friends are watching), albums
/// and books (a friend's Recently listened and read).
/// </summary>
public sealed class PlaybackWatcher : IHostedService
{
    private readonly ISessionManager _sessions;
    private readonly SocialStore _store;

    /// <summary>Initializes a new instance of the <see cref="PlaybackWatcher"/> class.</summary>
    /// <param name="sessions">The server's sessions.</param>
    /// <param name="store">Honu Social's store.</param>
    public PlaybackWatcher(ISessionManager sessions, SocialStore store)
    {
        _sessions = sessions;
        _store = store;
    }

    /// <inheritdoc />
    public Task StartAsync(CancellationToken cancellationToken)
    {
        _sessions.PlaybackStart += OnStart;
        return Task.CompletedTask;
    }

    /// <inheritdoc />
    public Task StopAsync(CancellationToken cancellationToken)
    {
        _sessions.PlaybackStart -= OnStart;
        return Task.CompletedTask;
    }

    private void OnStart(object? sender, PlaybackProgressEventArgs e)
    {
        (Guid? Id, Kind Kind) started = e.Item switch
        {
            Episode episode => (episode.SeriesId, Kind.Watch),
            Movie movie => (movie.Id, Kind.Watch),
            Audio audio => (audio.AlbumEntity?.Id, Kind.Listen),
            Book book => (book.Id, Kind.Read),
            _ => (null, Kind.Watch), // trailers, photos…
        };
        var id = started.Id;
        if (id is not { } item || item == Guid.Empty)
        {
            return;
        }

        foreach (var user in e.Users)
        {
            _store.Started(user.Id, item, started.Kind);
        }
    }
}
