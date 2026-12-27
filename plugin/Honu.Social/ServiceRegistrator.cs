using System.IO;
using Jellyfin.Data.Events.Users;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Events;
using MediaBrowser.Controller.Plugins;
using Microsoft.Extensions.DependencyInjection;

namespace Honu.Social;

/// <summary>Adds the store and the playback watcher to the server.</summary>
public class ServiceRegistrator : IPluginServiceRegistrator
{
    /// <inheritdoc />
    public void RegisterServices(IServiceCollection serviceCollection, IServerApplicationHost applicationHost)
    {
        serviceCollection.AddSingleton(sp => new SocialStore(Path.Combine(
            sp.GetRequiredService<IApplicationPaths>().PluginConfigurationsPath,
            "HonuSocial.json")));
        serviceCollection.AddSingleton(new JamStore());
        serviceCollection.AddSingleton(new PartyStore());
        serviceCollection.AddSingleton(new QueueStore());
        serviceCollection.AddScoped<IEventConsumer<UserDeletedEventArgs>, Forgetter>();
        serviceCollection.AddHostedService<PlaybackWatcher>();
    }
}
