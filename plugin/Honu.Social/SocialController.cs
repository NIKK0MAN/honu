using System;
using System.Globalization;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Net.Mime;
using System.Threading;
using System.Threading.Tasks;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Playlists;
using MediaBrowser.Controller.Providers;
using MediaBrowser.Model.Activity;
using MediaBrowser.Model.Entities;
using MediaBrowser.Controller.Session;
using Jellyfin.Data;
using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Database.Implementations.Enums;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Honu.Social;

/// <summary>
/// Honu Social's endpoints, for any signed-in user of this server. Each
/// answer is cut down here to what the asking user may see.
/// </summary>
[ApiController]
[Authorize]
[Route("HonuSocial")]
[RequestSizeLimit(2_000_000)]
[Produces(MediaTypeNames.Application.Json)]
public class SocialController : ControllerBase
{
    private readonly SocialStore _store;
    private readonly ISessionManager _sessions;
    private readonly IUserManager _users;
    private readonly ILibraryManager _library;
    private readonly JamStore _jams;
    private readonly PartyStore _parties;
    private readonly QueueStore _queues;
    private readonly IProviderManager _providers;
    private readonly IActivityManager _activity;

    /// <summary>Initializes a new instance of the <see cref="SocialController"/> class.</summary>
    /// <param name="store">Honu Social's store.</param>
    /// <param name="sessions">The server's sessions.</param>
    /// <param name="users">The server's users.</param>
    /// <param name="library">The server's library.</param>
    /// <param name="jams">The music jams.</param>
    /// <param name="parties">The watch parties.</param>
    /// <param name="queues">Each device's music queue.</param>
    /// <param name="providers">Saves item pictures.</param>
    /// <param name="activity">The dashboard's activity list, where reports go.</param>
    public SocialController(SocialStore store, ISessionManager sessions, IUserManager users, ILibraryManager library, JamStore jams, PartyStore parties, QueueStore queues, IProviderManager providers, IActivityManager activity)
    {
        _activity = activity;
        _providers = providers;
        _jams = jams;
        _parties = parties;
        _queues = queues;
        _store = store;
        _sessions = sessions;
        _users = users;
        _library = library;
    }

    private Guid Me => Guid.Parse(User.Claims.First(c => c.Type == "Jellyfin-UserId").Value);

    // Which of their devices is asking.
    private string Device => User.Claims.FirstOrDefault(c => c.Type == "Jellyfin-DeviceId")?.Value ?? string.Empty;

    // An item, if this person may see it: a library can be hidden from
    // them, or have an age limit (IsVisible knows only the age limit).
    private BaseItem? Visible(Guid item, Jellyfin.Database.Implementations.Entities.User? to) =>
        to != null && item != Guid.Empty && _library.GetItemById(item) is { } found && found.IsVisibleStandalone(to) ? found : null;

    /// <summary>
    /// Checks the asking user in (the app calls this every few seconds) and
    /// returns their status and everyone else's, with what they're playing.
    /// </summary>
    /// <param name="idle">No input on this device for 10 minutes.</param>
    /// <returns>Your status and your friends.</returns>
    [HttpGet("Friends")]
    public ActionResult<object> Friends([FromQuery] bool idle = false, [FromQuery] Guid? reading = null)
    {
        var me = Me;
        var viewer = _users.GetUserById(me);
        // Only a book that's really there: it's remembered as read.
        var book = reading is { } open && Visible(open, viewer) is MediaBrowser.Controller.Entities.Book ? reading : null;
        _store.CheckIn(me, idle, book, Device);
        var sessions = _sessions.Sessions.ToList();
        var friends = _users.GetUsers()
            // Disabled accounts aren't friends. (IsHidden only keeps a user
            // off the login screen, so it doesn't count here.)
            .Where(u => u.Id != me && !u.HasPermission(PermissionKind.IsDisabled) && !_store.Apart(me, u.Id))
            .Select(u =>
            {
                var theirs = sessions.Where(s => s.UserId == u.Id).ToList();
                // Something playing beats something paused (music left
                // paused on one device while reading on another).
                var playing = theirs
                    .Where(s => s.NowPlayingItem != null)
                    .OrderBy(s => s.PlayState?.IsPaused == true)
                    .ThenByDescending(s => s.LastPlaybackCheckIn)
                    .FirstOrDefault();
                // Honu checks in by itself (exactly); its Jellyfin session
                // lingers for minutes, and on a shared device can stay under
                // the last profile used. Other apps count by their session.
                var others = theirs.Where(s => s.Client != "Honu").ToList();
                var last = others.Count == 0 ? (DateTime?)null : others.Max(s => s.LastActivityDate);
                var shown = _store.Shown(u.Id, last, playing != null);
                // What shows (if you may see it): anything actually playing; else a book open
                // in Honu; else whatever is left paused.
                var theirBook = shown == "offline" || (playing != null && playing.PlayState?.IsPaused != true)
                    ? null
                    : _store.ReadingOf(u.Id) is Guid id ? Visible(id, viewer) : null;
                var item = shown == "offline" || theirBook != null || playing == null
                    || Visible(playing.NowPlayingItem!.Id, viewer) == null ? null : playing.NowPlayingItem;
                return new
                {
                    u.Id,
                    Name = u.Username,
                    // The picture's version: apps show a new one right away.
                    ImageTag = u.ProfileImage?.LastModified.Ticks.ToString(CultureInfo.InvariantCulture),
                    Status = shown,
                    Activity = theirBook != null
                        ? new { theirBook.Id, theirBook.Name, Type = BaseItemKind.Book, ArtId = theirBook.Id }
                        : item == null ? (object?)null : new
                    {
                        item.Id,
                        item.Name,
                        item.Type,
                        item.SeriesId,
                        item.SeriesName,
                        item.ParentIndexNumber,
                        item.IndexNumber,
                        item.RunTimeTicks,
                        item.Album,
                        item.AlbumId,
                        item.AlbumArtist,
                        item.Artists,
                        // Whose picture to show: the show's poster, the
                        // album's cover, else the item's own.
                        ArtId = item.Type == BaseItemKind.Episode && item.SeriesId != null
                            ? item.SeriesId
                            : item.Type == BaseItemKind.Audio && item.AlbumId != null
                            ? item.AlbumId
                            : item.Id,
                        playing!.PlayState?.PositionTicks,
                        playing.PlayState?.IsPaused,
                    },
                };
            })
            .OrderBy(f => f.Status == "offline")
            .ThenBy(f => f.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();
        return new
        {
            Status = _store.StatusOf(me),
            Friends = friends,
            // Apps offer Block and Report when this is here.
            Blocked = _store.BlockedBy(me).Select(id => new { Id = id, Name = UserName(id) }).Where(b => b.Name != null).ToList(),
            Admin = IsAdmin(viewer),
        };
    }

    private static bool IsAdmin(User? user) => user?.HasPermission(PermissionKind.IsAdministrator) == true;

    /// <summary>
    /// Blocks someone: from now on neither sees the other here, and they
    /// leave each other's jams and parties.
    /// </summary>
    /// <param name="id">Whom.</param>
    /// <returns>No content.</returns>
    [HttpPost("Block/{id}")]
    public ActionResult Block([FromRoute] Guid id)
    {
        var me = Me;
        if (id == me || UserName(id) == null)
        {
            return NotFound();
        }

        _store.Block(me, id, on: true);
        foreach (var (host, guest) in new[] { (me, id), (id, me) })
        {
            foreach (var jam in _jams.Of(host).Where(j => j.Host == host))
            {
                _jams.Remove(jam.Id, host, guest);
            }

            foreach (var party in _parties.Of(host).Where(p => p.Host == host))
            {
                _parties.Remove(party.Id, host, guest);
            }
        }

        return NoContent();
    }

    /// <summary>Unblocks someone.</summary>
    /// <param name="id">Whom.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Block/{id}")]
    public ActionResult Unblock([FromRoute] Guid id)
    {
        _store.Block(Me, id, on: false);
        return NoContent();
    }

    /// <summary>
    /// Reports someone's review, or their name or picture, to whoever runs
    /// the server: it's in the dashboard's Alerts, and a reported review is
    /// hidden from whoever reported it.
    /// </summary>
    /// <param name="report">Who, on what, and why.</param>
    /// <returns>No content.</returns>
    [HttpPost("Report")]
    public async Task<ActionResult> Report([FromBody] ReportBody report)
    {
        var me = Me;
        var about = UserName(report.UserId);
        var item = report.ItemId is { } itemId ? Visible(itemId, _users.GetUserById(me)) : null;
        if (about == null || report.UserId == me || (report.ItemId != null && item == null))
        {
            return NotFound();
        }

        // The app's own reasons are short; nobody writes the admin an essay.
        var reason = report.Reason.Length > 60 ? report.Reason[..60] : report.Reason;
        var review = item == null ? null : _store.ReviewsOf(item.Id, me).FirstOrDefault(r => r.UserId == report.UserId);
        if (_store.AlertsFull(me))
        {
            return StatusCode(429);
        }

        if (!_store.AddReport(me, report.UserId, item?.Id))
        {
            return NoContent();
        }

        // Jellyfin keeps 512 characters of each.
        static string Cut(string s) => s.Length > 500 ? s[..500] : s;
        await _activity.CreateAsync(new ActivityLog(
            Cut(item == null ? $"{NameOf(me)} reported {about} in Honu" : $"{NameOf(me)} reported {about}'s review of {item.Name} in Honu"),
            "HonuSocialReport",
            // No user: the dashboard lists it under Alerts, not Activity.
            Guid.Empty)
        {
            LogSeverity = LogLevel.Warning,
            ShortOverview = reason,
            Overview = Cut($"{reason}{(review?.Text == null ? string.Empty : $": \"{review.Text}\"")}"),
        }).ConfigureAwait(false);
        return NoContent();
    }

    /// <summary>The asking user's Honu closed or switched profile: offline now.</summary>
    /// <returns>No content.</returns>
    [HttpPost("Bye")]
    public ActionResult Bye()
    {
        _store.CheckOut(Me, Device);
        return NoContent();
    }

    /// <summary>Sets the asking user's status.</summary>
    /// <param name="status">Online, Away, Dnd or Invisible.</param>
    /// <returns>No content.</returns>
    [HttpPost("Status")]
    public ActionResult SetStatus([FromQuery] Status status)
    {
        _store.SetStatus(Me, status);
        return NoContent();
    }

    /// <summary>
    /// A friend's profile: what they watched, listened to and read
    /// lately and their favourite films and shows, only those the asking
    /// user may see.
    /// </summary>
    /// <param name="id">The friend's user id.</param>
    /// <returns>Item ids: Recent (watched), Listened (albums), Read (books) and Favourites.</returns>
    [HttpGet("Friend/{id}")]
    public ActionResult<object> Friend([FromRoute] Guid id)
    {
        var viewer = _users.GetUserById(Me);
        var friend = _users.GetUserById(id);
        if (viewer == null || friend == null || friend.HasPermission(PermissionKind.IsDisabled) || _store.Apart(viewer.Id, id))
        {
            return NotFound();
        }

        bool CanSee(Guid item) => Visible(item, viewer) != null;
        // Invisible hides these too, except from yourself.
        var hidden = id != Me && _store.Hidden(id);
        var favourites = hidden ? new List<Guid>() : _library.GetItemList(new InternalItemsQuery(friend)
        {
            IsFavorite = true,
            IncludeItemTypes = new[] { BaseItemKind.Movie, BaseItemKind.Series },
            Recursive = true,
            Limit = 40,
        })
            .Select(i => i.Id)
            .Where(CanSee)
            .Take(24)
            .ToList();
        return new
        {
            Recent = _store.RecentOf(id, CanSee, Kind.Watch),
            Listened = _store.RecentOf(id, CanSee, Kind.Listen),
            Read = _store.RecentOf(id, CanSee, Kind.Read),
            Favourites = favourites,
            // Keyed as the app writes ids everywhere else (no dashes):
            // a dictionary's keys skip Jellyfin's id format.
            Stars = _store.StarsBy(id).Where(e => !hidden && CanSee(e.Key)).ToDictionary(e => e.Key.ToString("N"), e => e.Value),
        };
    }

    /// <summary>
    /// Everyone's reviews of a film or show: yours first, the
    /// average of all stars, and who wrote each.
    /// </summary>
    /// <param name="itemId">The film or show.</param>
    /// <returns>Average, Count and Reviews.</returns>
    [HttpGet("Reviews/{itemId}")]
    public ActionResult<object> Reviews([FromRoute] Guid itemId)
    {
        var me = Me;
        var viewer = _users.GetUserById(me);
        if (Visible(itemId, viewer) == null)
        {
            return NotFound();
        }

        var reviews = _store.ReviewsOf(itemId, me, IsAdmin(viewer))
            .Select(r => (Review: r, User: _users.GetUserById(r.UserId)))
            .Where(x => x.User != null && !x.User.HasPermission(PermissionKind.IsDisabled))
            .Select(x => new
            {
                x.Review.UserId,
                Name = x.User!.Username,
                x.Review.Stars,
                x.Review.Text,
                x.Review.At,
                Mine = x.Review.UserId == me,
            })
            .ToList();
        return new
        {
            Average = reviews.Count == 0 ? (double?)null : Math.Round(reviews.Average(r => r.Stars), 1),
            Count = reviews.Count,
            Reviews = reviews,
        };
    }

    /// <summary>Saves your review, replacing your old one.</summary>
    /// <param name="itemId">The film or show.</param>
    /// <param name="review">Stars (1–10) and optional text (up to 280).</param>
    /// <returns>No content.</returns>
    [HttpPost("Reviews/{itemId}")]
    public ActionResult SaveReview([FromRoute] Guid itemId, [FromBody] ReviewBody review)
    {
        var me = Me;
        var viewer = _users.GetUserById(me);
        if (Visible(itemId, viewer) is not (Series or (Video and not Episode)))
        {
            return NotFound();
        }

        // Jellyfin reads "NaN" as a number.
        if (!double.IsFinite(review.Stars))
        {
            return BadRequest();
        }

        if (WordFilter.Refuses(review.Text))
        {
            return UnprocessableEntity();
        }

        _store.SetReview(me, itemId, review.Stars, review.Text);
        return NoContent();
    }

    /// <summary>Deletes your review, or (an admin) someone else's.</summary>
    /// <param name="itemId">The film or show.</param>
    /// <param name="userId">Whose; yours when left out.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Reviews/{itemId}")]
    public ActionResult DeleteReview([FromRoute] Guid itemId, [FromQuery] Guid? userId = null)
    {
        var whose = userId ?? Me;
        if (whose != Me && !IsAdmin(_users.GetUserById(Me)))
        {
            return Forbid();
        }

        _store.DeleteReview(whose, itemId);
        return NoContent();
    }

    /// <summary>Films and series friends started lately.</summary>
    /// <returns>Item ids with who watched them, newest first.</returns>
    [HttpGet("Recent")]
    public ActionResult<object> Recent()
    {
        var me = Me;
        var user = _users.GetUserById(me);
        if (user == null)
        {
            return Unauthorized();
        }

        return _store
            .Recent(me, id => Visible(id, user) != null, id => _users.GetUserById(id)?.HasPermission(PermissionKind.IsDisabled) == false && !_store.Apart(me, id))
            .Select(r => new { r.ItemId, r.UserIds, r.At })
            .ToList();
    }

    /// <summary>This device's queue changed: what it holds and which song plays.</summary>
    /// <param name="queue">The device id, its song ids and the playing one's place.</param>
    /// <returns>No content.</returns>
    [HttpPost("Queue")]
    public ActionResult SetQueue([FromBody] QueueBody queue)
    {
        if (string.IsNullOrEmpty(queue.DeviceId))
        {
            return BadRequest();
        }

        queue.ItemIds ??= Array.Empty<string>();
        // Stamped here: other devices work out the moment from its age, so
        // the devices' clocks never matter.
        queue.At = DateTime.UtcNow;
        return _queues.Set(Me, queue) ? NoContent() : BadRequest();
    }

    /// <summary>Your devices' queues (only yours).</summary>
    /// <returns>Each device's id, song ids and the playing one's place.</returns>
    [HttpGet("Queues")]
    public ActionResult<object> GetQueues()
    {
        return _queues.Of(Me)
            .Select(q => new
            {
                q.DeviceId,
                q.ItemIds,
                q.Index,
                q.PositionMs,
                q.Playing,
                AgeMs = (long)(DateTime.UtcNow - q.At).TotalMilliseconds,
            })
            .ToList();
    }

    // --- Jams --------------------------------------------------

    // The server throws on an empty id (an old playlist without an owner).
    private string? UserName(Guid id) => id == Guid.Empty ? null : _users.GetUserById(id)?.Username;

    private string NameOf(Guid id) => UserName(id) ?? string.Empty;

    // Someone else's jam or party can hold two people who blocked each other.
    private List<object> People(IEnumerable<Guid> ids, Guid me) =>
        ids.Where(p => !_store.Apart(p, me)).Select(p => (object)new { Id = p, Name = NameOf(p) }).ToList();

    // [have]: the marks of queues the asker has already, left out (without
    // dashes, as Jellyfin writes ids).
    private object View(Jam jam, Guid me, string? have = null) => new
    {
        jam.Id,
        Host = new { Id = jam.Host, Name = NameOf(jam.Host) },
        DeviceId = jam.Host == me ? jam.DeviceId : string.Empty,
        jam.GuestsControl,
        Members = People(jam.Members, me),
        Invited = People(jam.Invited, me),
        jam.ItemsRev,
        Items = have?.Contains(jam.ItemsRev.ToString("N"), StringComparison.OrdinalIgnoreCase) == true ? null : jam.State.Items!.Select(s => new { s.ItemId, AddedBy = s.AddedBy is { } by && _store.Apart(by, me) ? null : s.AddedBy }),
        jam.State.Index,
        jam.State.PositionMs,
        jam.State.Playing,
        jam.State.Volume,
        AgeMs = (long)(DateTime.UtcNow - jam.HostSeen).TotalMilliseconds,
        Role = jam.Host == me ? "host"
            : jam.Members.Contains(me) ? "member"
            : jam.Invited.Contains(me) ? "invited"
            : "none",
    };

    /// <summary>Starts a jam on the asking user's device.</summary>
    /// <param name="body">The device, the queue, and what guests may do.</param>
    /// <returns>The jam.</returns>
    [HttpPost("Jam")]
    public ActionResult<object> StartJam([FromBody] StartJamBody body)
    {
        if (string.IsNullOrEmpty(body.DeviceId) || body.DeviceId.Length > QueueStore.DeviceIdMax || body.State?.Valid != true)
        {
            return BadRequest();
        }

        return View(_jams.Start(Me, body.DeviceId, body.GuestsControl, body.State), Me);
    }

    /// <summary>The jams you host, are in, or are invited to.</summary>
    /// <param name="have">The marks (ItemsRev) of queues the app has, which aren't sent again.</param>
    /// <returns>Those jams.</returns>
    [HttpGet("Jams")]
    public ActionResult<object> Jams([FromQuery] string? have = null)
    {
        var me = Me;
        return _jams.Of(me).Select(j => View(j, me, have)).ToList();
    }

    /// <summary>A jam by its id (a Honu nearby announced it on the Wi-Fi).</summary>
    /// <param name="id">The jam's id.</param>
    /// <returns>The jam, or not found once it's over.</returns>
    [HttpGet("Jam/{id}")]
    public ActionResult<object> GetJam(Guid id) =>
        _jams.Get(id, Me) is { } jam && !_store.Apart(jam.Host, Me) ? View(jam, Me) : NotFound();

    /// <summary>The host's check-in (every few seconds).</summary>
    /// <param name="id">The jam's id.</param>
    /// <param name="body">Its queue and place, and the last command done.</param>
    /// <returns>Commands still to do.</returns>
    [HttpPost("Jam/{id}/State")]
    public ActionResult<object> HostState(Guid id, [FromBody] HostStateBody body) =>
        body.State is not { } state || (state.Items is not null && !state.Valid) ? BadRequest()
        : _jams.HostState(id, Me, body.State, body.Ack) is { } commands ? commands : NotFound();

    /// <summary>Joins a jam.</summary>
    /// <param name="id">The jam's id.</param>
    /// <returns>The jam.</returns>
    [HttpPost("Jam/{id}/Join")]
    public ActionResult<object> JoinJam(Guid id) =>
        _jams.Get(id, Me) is { } open && !_store.Apart(open.Host, Me) && _jams.Join(id, Me) && _jams.Get(id, Me) is { } jam ? View(jam, Me) : NotFound();

    /// <summary>Leaves a jam, or turns down its invite.</summary>
    /// <param name="id">The jam's id.</param>
    /// <returns>No content.</returns>
    [HttpPost("Jam/{id}/Leave")]
    public ActionResult LeaveJam(Guid id)
    {
        _jams.Leave(id, Me);
        return NoContent();
    }

    /// <summary>The host invites someone.</summary>
    /// <param name="id">The jam's id.</param>
    /// <param name="userId">Who.</param>
    /// <returns>No content.</returns>
    [HttpPost("Jam/{id}/Invite/{userId}")]
    public ActionResult Invite(Guid id, Guid userId) =>
        _users.GetUserById(userId) != null && !_store.Apart(Me, userId) && _jams.Invite(id, Me, userId) ? NoContent() : NotFound();

    /// <summary>The host removes someone.</summary>
    /// <param name="id">The jam's id.</param>
    /// <param name="userId">Who.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Jam/{id}/People/{userId}")]
    public ActionResult RemoveFromJam(Guid id, Guid userId) =>
        _jams.Remove(id, Me, userId) ? NoContent() : NotFound();

    /// <summary>A guest adds songs or (when allowed) controls the music.</summary>
    /// <param name="id">The jam's id.</param>
    /// <param name="command">What to do.</param>
    /// <returns>No content, or forbidden.</returns>
    [HttpPost("Jam/{id}/Command")]
    public ActionResult JamCommand(Guid id, [FromBody] JamCommand command) =>
        _jams.Command(id, Me, command) ? NoContent() : StatusCode(403);

    // --- Watch parties ---------------------------------

    private object PartyView(Party party, Guid me)
    {
        var item = Guid.TryParse(party.ItemId, out var itemId) ? Visible(itemId, _users.GetUserById(me)) : null;
        return new
        {
            party.Id,
            Host = new { Id = party.Host, Name = NameOf(party.Host) },
            party.GroupId,
            Item = item == null ? null : new
            {
                item.Id,
                item.Name,
                Type = item.GetBaseItemKind(),
                SeriesName = (item as MediaBrowser.Controller.Entities.TV.Episode)?.SeriesName,
                item.ParentIndexNumber,
                item.IndexNumber,
            },
            Members = People(party.Members, me),
            Invited = People(party.Invited, me),
            Role = party.Host == me ? "host"
                : party.Members.Contains(me) ? "member"
                : party.Invited.Contains(me) ? "invited"
                : "none",
        };
    }

    /// <summary>Starts a watch party around the asking user's SyncPlay group.</summary>
    /// <param name="body">The group and what's playing.</param>
    /// <returns>The party.</returns>
    [HttpPost("Party")]
    public ActionResult<object> StartParty([FromBody] StartPartyBody body)
    {
        if (!QueueStore.IsId(body.GroupId) || !QueueStore.IsId(body.ItemId))
        {
            return BadRequest();
        }

        return PartyView(_parties.Start(Me, body.GroupId, body.ItemId, Device), Me);
    }

    /// <summary>The parties you host, are in, or are invited to (a host's check-in).</summary>
    /// <param name="itemId">The host: what's playing now.</param>
    /// <returns>Those parties.</returns>
    [HttpGet("Parties")]
    public ActionResult<object> Parties([FromQuery] string? itemId = null)
    {
        var me = Me;
        return _parties.Of(me, QueueStore.IsId(itemId) ? itemId : null, Device).Select(p => PartyView(p, me)).ToList();
    }

    /// <summary>The host invites someone.</summary>
    /// <param name="id">The party's id.</param>
    /// <param name="userId">Who.</param>
    /// <returns>No content.</returns>
    [HttpPost("Party/{id}/Invite/{userId}")]
    public ActionResult InviteToParty(Guid id, Guid userId) =>
        _users.GetUserById(userId) != null && !_store.Apart(Me, userId) && _parties.Invite(id, Me, userId) ? NoContent() : NotFound();

    /// <summary>An invited person joins.</summary>
    /// <param name="id">The party's id.</param>
    /// <returns>The party (with its SyncPlay group).</returns>
    [HttpPost("Party/{id}/Join")]
    public ActionResult<object> JoinParty(Guid id) =>
        _parties.Join(id, Me) is { } party ? PartyView(party, Me) : NotFound();

    /// <summary>Leaves a party, or turns down its invite.</summary>
    /// <param name="id">The party's id.</param>
    /// <returns>No content.</returns>
    [HttpPost("Party/{id}/Leave")]
    public ActionResult LeaveParty(Guid id)
    {
        _parties.Leave(id, Me);
        return NoContent();
    }

    /// <summary>The host removes someone.</summary>
    /// <param name="id">The party's id.</param>
    /// <param name="userId">Who.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Party/{id}/People/{userId}")]
    public ActionResult RemoveFromParty(Guid id, Guid userId) =>
        _parties.Remove(id, Me, userId) ? NoContent() : NotFound();

    /// <summary>The host ends the party.</summary>
    /// <param name="id">The party's id.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Party/{id}")]
    public ActionResult EndParty(Guid id)
    {
        _parties.End(id, Me);
        return NoContent();
    }

    /// <summary>The host ends the jam.</summary>
    /// <param name="id">The jam's id.</param>
    /// <returns>No content.</returns>
    [HttpDelete("Jam/{id}")]
    public ActionResult EndJam(Guid id)
    {
        _jams.End(id, Me);
        return NoContent();
    }

    /// <summary>
    /// Sets a playlist's cover picture. Jellyfin only lets admins set item
    /// pictures; this lets whoever may edit the playlist (its owner, or a
    /// friend it's shared with as Can edit) set its picture.
    /// </summary>
    /// <param name="id">The playlist id.</param>
    /// <returns>No content; 403 when the asking user may not edit it.</returns>
    [HttpPost("Playlist/{id}/Image")]
    [Consumes("image/jpeg", "image/png")]
    [RequestSizeLimit(20_000_000)]
    public async Task<ActionResult> SetPlaylistImage(Guid id)
    {
        if (_library.GetItemById(id) is not Playlist playlist)
        {
            return NotFound();
        }

        // Who may edit it in Jellyfin: its owner, or a Can edit share.
        if (!playlist.OwnerUserId.Equals(Me) && !playlist.Shares.Any(s => s.CanEdit && s.UserId.Equals(Me)))
        {
            return Forbid();
        }

        // Base64, like Jellyfin's own image upload, so the app sends both the same way.
        string text;
        using (var reader = new StreamReader(Request.Body))
        {
            text = await reader.ReadToEndAsync().ConfigureAwait(false);
        }

        byte[] bytes;
        try
        {
            bytes = Convert.FromBase64String(text);
        }
        catch (FormatException)
        {
            return BadRequest("Not base64.");
        }

        var mime = Request.ContentType!.Split(';')[0].Trim();
        using var stream = new MemoryStream(bytes);
        await _providers.SaveImage(playlist, stream, mime, ImageType.Primary, null, CancellationToken.None).ConfigureAwait(false);
        await playlist.UpdateToRepositoryAsync(ItemUpdateType.ImageUpdate, CancellationToken.None).ConfigureAwait(false);
        return NoContent();
    }

    /// <summary>
    /// Who made each playlist, and who else may edit it (not who may only
    /// listen): names and ids alone, and only for playlists the asking user
    /// may see. Jellyfin's own playlist answers leave the owner out.
    /// </summary>
    /// <param name="ids">The playlists' ids, comma separated.</param>
    /// <returns>One entry a playlist found and visible; others are left out.</returns>
    [HttpGet("PlaylistOwners")]
    public ActionResult<object> PlaylistOwners([FromQuery] string ids)
    {
        var viewer = _users.GetUserById(Me);
        if (viewer == null)
        {
            return Forbid();
        }

        return (ids ?? string.Empty)
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Take(200)
            .Select(s => Guid.TryParse(s, out var id) && id != Guid.Empty ? _library.GetItemById(id) as Playlist : null)
            .Where(p => p != null && p.IsVisible(viewer))
            .Select(p => new
            {
                Id = p!.Id.ToString("N", CultureInfo.InvariantCulture),
                OwnerId = p.OwnerUserId.ToString("N", CultureInfo.InvariantCulture),
                Owner = UserName(p.OwnerUserId),
                Editors = p.Shares
                    .Where(s => s.CanEdit && !s.UserId.Equals(p.OwnerUserId))
                    .Select(s => (Id: s.UserId, Name: UserName(s.UserId)))
                    .Where(e => e.Name != null)
                    .Select(e => new { Id = e.Id.ToString("N", CultureInfo.InvariantCulture), e.Name })
                    .ToArray(),
            })
            .ToArray();
    }
}

/// <summary>Starting a watch party: its SyncPlay group and what's playing.</summary>
public sealed class StartPartyBody
{
    /// <summary>Gets or sets the SyncPlay group guests join.</summary>
    public string GroupId { get; set; } = string.Empty;

    /// <summary>Gets or sets what's playing.</summary>
    public string ItemId { get; set; } = string.Empty;
}

/// <summary>Starting a jam: the host's device and queue, and what guests may do.</summary>
public sealed class StartJamBody
{
    /// <summary>Gets or sets the host's device id.</summary>
    public string DeviceId { get; set; } = string.Empty;

    /// <summary>Gets or sets a value indicating whether guests may skip, pause and reorder.</summary>
    public bool GuestsControl { get; set; }

    /// <summary>Gets or sets the queue as it starts.</summary>
    public JamState State { get; set; } = new();
}

/// <summary>The host's check-in: its state, and the last command it did.</summary>
public sealed class HostStateBody
{
    /// <summary>Gets or sets the host's queue and place.</summary>
    public JamState State { get; set; } = new();

    /// <summary>Gets or sets the last command number done.</summary>
    public long Ack { get; set; }
}

/// <summary>A device's music queue as the app shares it.</summary>
public sealed class QueueBody
{
    /// <summary>Gets or sets the device's id.</summary>
    public string DeviceId { get; set; } = string.Empty;

    /// <summary>Gets or sets the queued songs' ids, in order.</summary>
    public string[] ItemIds { get; set; } = Array.Empty<string>();

    /// <summary>Gets or sets the playing song's place in <see cref="ItemIds"/>.</summary>
    public int Index { get; set; }

    /// <summary>Gets or sets where in that song it was, in milliseconds, when shared.</summary>
    public long PositionMs { get; set; }

    /// <summary>Gets or sets a value indicating whether it was playing (not paused).</summary>
    public bool Playing { get; set; }

    /// <summary>Gets or sets when the server got it (set by the server).</summary>
    public DateTime At { get; set; }
}

/// <summary>A report as the app sends it.</summary>
public sealed class ReportBody
{
    /// <summary>Gets or sets whom it's about.</summary>
    public Guid UserId { get; set; }

    /// <summary>Gets or sets the film or show their review is on; null: the person.</summary>
    public Guid? ItemId { get; set; }

    /// <summary>Gets or sets why, as the app words it.</summary>
    public string Reason { get; set; } = string.Empty;
}

/// <summary>A review as the app sends it.</summary>
public sealed class ReviewBody
{
    /// <summary>Gets or sets the stars, 1 to 10.</summary>
    public double Stars { get; set; }

    /// <summary>Gets or sets the optional words.</summary>
    public string? Text { get; set; }
}
