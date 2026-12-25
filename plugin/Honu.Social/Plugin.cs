// Honu Social: who's online, statuses and what friends
// watch, shared between the users of this server. Jellyfin only lets admins
// see other users' sessions, so this runs on the server and decides what
// each user may see. Someone Invisible, or who never opened Honu, shares
// nothing but the reviews they wrote.
using System;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Common.Plugins;
using MediaBrowser.Model.Plugins;
using MediaBrowser.Model.Serialization;

namespace Honu.Social;

/// <summary>The plugin itself (no settings page: nothing to configure).</summary>
public class Plugin : BasePlugin<BasePluginConfiguration>
{
    /// <summary>Initializes a new instance of the <see cref="Plugin"/> class.</summary>
    /// <param name="paths">Server paths.</param>
    /// <param name="xml">Server XML serializer.</param>
    public Plugin(IApplicationPaths paths, IXmlSerializer xml)
        : base(paths, xml)
    {
    }

    /// <inheritdoc />
    public override string Name => "Honu Social";

    /// <inheritdoc />
    public override string Description =>
        "For the Honu app: friends' statuses, reviews, jams and watch parties. "
        + "Everyone on this server who has opened Honu shows the others what they play, "
        + "in any Jellyfin app, unless they set themselves to Invisible.";

    /// <inheritdoc />
    public override Guid Id => Guid.Parse("6f0c2a4e-8b1d-4c7e-9a35-2d6e1b0f7c43");
}
