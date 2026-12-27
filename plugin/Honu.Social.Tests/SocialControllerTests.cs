using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Security.Claims;
using System.Text.Json;
using System.Threading.Tasks;
using Honu.Social;
using Jellyfin.Data;
using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Database.Implementations.Enums;
using MediaBrowser.Controller.Entities.Movies;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
using MediaBrowser.Model.Activity;
using MediaBrowser.Model.Dto;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

// What the endpoints themselves let through, with a pretend server behind them.
public class SocialControllerTests
{
    private readonly User _ana = NewUser("ana");
    private readonly User _bo = NewUser("bo");
    private readonly SocialStore _store = new(null, () => DateTime.UtcNow);
    private readonly List<ActivityLog> _alerts = [];
    private readonly Film _film = new() { Id = Guid.NewGuid(), Name = "Red" };
    private readonly Song _song = new() { Id = Guid.NewGuid(), Name = "Blue" };

    [Fact]
    public void NothingAnswersWithoutSigningIn()
    {
        var controllers = typeof(SocialController).Assembly.GetTypes()
            .Where(t => typeof(ControllerBase).IsAssignableFrom(t)).ToList();
        Assert.NotEmpty(controllers);
        foreach (var c in controllers)
        {
            Assert.NotNull(c.GetCustomAttribute<AuthorizeAttribute>());
            Assert.DoesNotContain(
                c.GetMethods().Cast<MemberInfo>().Append(c),
                m => m.GetCustomAttribute<AllowAnonymousAttribute>() != null);
        }
    }

    [Fact]
    public void FriendsSeeWhatYouPlay()
    {
        _store.CheckIn(_ana.Id, idle: false);
        var ana = AnaAsBoSeesHer();
        Assert.Equal("online", ana.GetProperty("Status").GetString());
        Assert.Equal("Red", ana.GetProperty("Activity").GetProperty("Name").GetString());
    }

    [Fact]
    public void InvisibleShowsNothing()
    {
        _store.CheckIn(_ana.Id, idle: false);
        _store.SetStatus(_ana.Id, Status.Invisible);
        ShowsNothing();
    }

    [Fact]
    public void NeverOpenedHonuShowsNothing() => ShowsNothing();

    [Fact]
    public void ATitleYouMayNotOpenStaysHidden()
    {
        _store.CheckIn(_ana.Id, idle: false);
        _film.Hidden = true;
        Assert.Equal(JsonValueKind.Null, AnaAsBoSeesHer().GetProperty("Activity").ValueKind);
    }

    [Fact]
    public void APartyWithNoRealItemStillOpens()
    {
        // The server throws when asked for an empty id.
        var parties = new PartyStore();
        var party = parties.Start(_ana.Id, "g", Guid.Empty.ToString());
        parties.Invite(party.Id, _ana.Id, _bo.Id);
        var json = JsonSerializer.SerializeToElement(Controller(parties: parties).Parties().Value);
        Assert.Equal(JsonValueKind.Null, json[0].GetProperty("Item").ValueKind);
    }

    [Fact]
    public void BlockedPeopleSeeNothingOfEachOther()
    {
        _store.CheckIn(_ana.Id, idle: false);
        _store.SetReview(_ana.Id, _film.Id, 2, "Bo is awful");
        var parties = new PartyStore();
        var party = parties.Start(_ana.Id, "g", _film.Id.ToString());
        parties.Invite(party.Id, _ana.Id, _bo.Id);

        // Bo's Friends answer names Ana once: as blocked, not as a friend.
        Controller(parties: parties).Block(_ana.Id);
        var friends = JsonSerializer.SerializeToElement(Controller().Friends().Value);
        Assert.Empty(friends.GetProperty("Friends").EnumerateArray());
        Assert.Equal("ana", friends.GetProperty("Blocked")[0].GetProperty("Name").GetString());
        Assert.IsType<NotFoundResult>(Controller().Friend(_ana.Id).Result);
        Assert.Empty(_store.ReviewsOf(_film.Id, _bo.Id));
        Assert.Empty(parties.Of(_bo.Id));

        // And the other way round.
        Assert.True(_store.Apart(_ana.Id, _bo.Id));
        Controller().Unblock(_ana.Id);
        Assert.Single(_store.ReviewsOf(_film.Id, _bo.Id));
    }

    [Fact]
    public async Task AReportReachesTheAdminOnceAndHidesTheReview()
    {
        _store.SetReview(_ana.Id, _film.Id, 2, "Bo is awful");
        var report = new ReportBody { UserId = _ana.Id, ItemId = _film.Id, Reason = "Bullying" };
        await Controller().Report(report);
        await Controller().Report(report);
        var entry = Assert.Single(_alerts);
        Assert.Equal("bo reported ana's review of Red in Honu", entry.Name);
        Assert.Equal(Guid.Empty, entry.UserId);
        Assert.Contains("Bo is awful", entry.Overview);
        Assert.Empty(_store.ReviewsOf(_film.Id, _bo.Id));
        Assert.Single(_store.ReviewsOf(_film.Id, _ana.Id));
    }

    [Fact]
    public void OnlyAnAdminDeletesSomeoneElsesReview()
    {
        _store.SetReview(_ana.Id, _film.Id, 2, null);
        Assert.IsType<ForbidResult>(Controller().DeleteReview(_film.Id, _ana.Id));
        _bo.SetPermission(PermissionKind.IsAdministrator, true);
        Controller().DeleteReview(_film.Id, _ana.Id);
        Assert.Empty(_store.ReviewsOf(_film.Id, _ana.Id));
    }

    [Fact]
    public void SlursAreRefusedAndOrdinaryWordsAreNot()
    {
        Assert.IsType<UnprocessableEntityResult>(Controller().SaveReview(_film.Id, new() { Stars = 2, Text = "Kill  yourself!" }));
        Assert.True(WordFilter.Refuses("what a R3tarded film"));
        Assert.False(WordFilter.Refuses("This damn film killed me. Pakistan, a tycoon, spicy raccoons. En retard."));
        Assert.Empty(_store.ReviewsOf(_film.Id, _bo.Id));
    }

    [Fact]
    public void BlockingTheAdminHidesNoReviewFromThem()
    {
        _store.SetReview(_ana.Id, _film.Id, 2, "Awful");
        _store.Block(_ana.Id, _bo.Id, on: true);
        Assert.Equal(0, Count());
        _bo.SetPermission(PermissionKind.IsAdministrator, true);
        Assert.Equal(1, Count());
        // Whom they blocked themselves stays away.
        _store.Block(_bo.Id, _ana.Id, on: true);
        Assert.Equal(0, Count());

        int Count() => JsonSerializer.SerializeToElement(Controller().Reviews(_film.Id).Value).GetProperty("Count").GetInt32();
    }

    [Fact]
    public void SomeoneBlockedStaysOutOfOthersParties()
    {
        var host = Guid.NewGuid();
        var parties = new PartyStore();
        var party = parties.Start(host, "g", Guid.Empty.ToString());
        parties.Invite(party.Id, host, _ana.Id);
        parties.Invite(party.Id, host, _bo.Id);
        Assert.Contains("ana", Seen());
        _store.Block(_ana.Id, _bo.Id, on: true);
        Assert.DoesNotContain("ana", Seen());

        string Seen() => JsonSerializer.Serialize(Controller(parties: parties).Parties().Value);
    }

    [Fact]
    public void OnlyFilmsAndShowsTakeReviews()
    {
        Assert.IsType<NoContentResult>(Controller().SaveReview(_film.Id, new() { Stars = 2 }));
        Assert.IsType<NotFoundResult>(Controller().SaveReview(_song.Id, new() { Stars = 2 }));
    }

    [Fact]
    public void APartyNeedsRealIds()
    {
        var parties = new PartyStore();
        Assert.IsType<BadRequestResult>(Controller(parties: parties).StartParty(new() { GroupId = new string('x', 1000), ItemId = _film.Id.ToString() }).Result);
        Assert.IsType<BadRequestResult>(Controller(parties: parties).StartParty(new() { GroupId = Guid.NewGuid().ToString(), ItemId = "x" }).Result);
        parties.Start(_bo.Id, "g", Guid.Empty.ToString(), "d");
        Controller(parties: parties).Parties(new string('x', 1000));
        Assert.Equal(Guid.Empty.ToString(), Assert.Single(parties.Of(_bo.Id)).ItemId);
    }

    [Fact]
    public void AReviewNeedsARealNumber() =>
        Assert.IsType<BadRequestResult>(Controller().SaveReview(_film.Id, new() { Stars = double.NaN }));

    [Fact]
    public void OnlyTheHostSeesWhichDeviceTheJamIsOn()
    {
        var jams = new JamStore();
        jams.Start(_ana.Id, "anas-mac", false, new());
        var jam = jams.Of(_ana.Id).Single();
        jams.Join(jam.Id, _bo.Id);
        Assert.DoesNotContain("anas-mac", JsonSerializer.Serialize(Controller(jams: jams).Jams().Value));
        jams.Start(_bo.Id, "bos-mac", false, new());
        Assert.Contains("bos-mac", JsonSerializer.Serialize(Controller(jams: jams).Jams().Value));
    }

    private void ShowsNothing()
    {
        var ana = AnaAsBoSeesHer();
        Assert.Equal("offline", ana.GetProperty("Status").GetString());
        Assert.Equal(JsonValueKind.Null, ana.GetProperty("Activity").ValueKind);
    }

    // Ana is playing the film; Bo asks for friends.
    private JsonElement AnaAsBoSeesHer()
    {
        var sessions = Fake.Of<ISessionManager>([]);
        var playing = new SessionInfo(sessions, NullLogger.Instance)
        {
            UserId = _ana.Id,
            Client = "Jellyfin Web",
            LastActivityDate = DateTime.UtcNow,
            NowPlayingItem = new BaseItemDto { Id = _film.Id, Name = _film.Name, Type = BaseItemKind.Movie },
        };
        var answer = Controller(playing).Friends();
        var json = JsonSerializer.SerializeToElement((answer.Result as ObjectResult)?.Value ?? answer.Value);
        return Find(json, "ana")!.Value;
    }

    // As Bo asks.
    private SocialController Controller(SessionInfo? playing = null, PartyStore? parties = null, JamStore? jams = null) =>
        new SocialController(
            _store,
            Fake.Of<ISessionManager>(new() { ["get_Sessions"] = _ => playing == null ? [] : new[] { playing } }),
            Fake.Of<IUserManager>(new()
            {
                ["GetUsers"] = _ => new[] { _ana, _bo },
                ["GetUserById"] = a => new[] { _ana, _bo }.FirstOrDefault(u => u.Id == (Guid)a[0]!),
            }),
            Fake.Of<ILibraryManager>(new() { ["GetItemById"] = a => (Guid)a[0]! == Guid.Empty ? throw new ArgumentException("empty")
                : (Guid)a[0]! == _film.Id ? _film : (Guid)a[0]! == _song.Id ? _song : null }),
            jams ?? new JamStore(),
            parties!,
            null!,
            null!,
            Fake.Of<IActivityManager>(new() { ["CreateAsync"] = a => { _alerts.Add((ActivityLog)a[0]!); return Task.CompletedTask; } }))
        {
            ControllerContext = new ControllerContext
            {
                HttpContext = new DefaultHttpContext
                {
                    User = new ClaimsPrincipal(new ClaimsIdentity(
                        [new Claim("Jellyfin-UserId", _bo.Id.ToString()), new Claim("Jellyfin-DeviceId", "d")])),
                },
            },
        };

    private static JsonElement? Find(JsonElement at, string name) => at.ValueKind switch
    {
        JsonValueKind.Object when at.TryGetProperty("Name", out var n) && n.ValueEquals(name) => at,
        JsonValueKind.Object => at.EnumerateObject().Select(p => Find(p.Value, name)).FirstOrDefault(f => f != null),
        JsonValueKind.Array => at.EnumerateArray().Select(e => Find(e, name)).FirstOrDefault(f => f != null),
        _ => null,
    };

    private static User NewUser(string name)
    {
        var user = new User(name, "auth", "reset") { Id = Guid.NewGuid() };
        user.AddDefaultPermissions();
        return user;
    }

    private sealed class Song : MediaBrowser.Controller.Entities.Audio.Audio
    {
        public override bool IsVisibleStandalone(User user) => true;
    }

    // Jellyfin's own check needs a whole server behind it.
    private sealed class Film : Movie
    {
        public bool Hidden { get; set; }

        // A library they can't open: only this one knows.
        public override bool IsVisible(User user, bool skipAllowedTagsCheck = false) => true;

        public override bool IsVisibleStandalone(User user) => !Hidden;
    }
}

// One of the server's interfaces, answering only what a test gives it.
public class Fake : DispatchProxy
{
    private Dictionary<string, Func<object?[], object?>> _answers = [];

    public static T Of<T>(Dictionary<string, Func<object?[], object?>> answers)
        where T : class
    {
        var fake = Create<T, Fake>();
        ((Fake)(object)fake)._answers = answers;
        return fake;
    }

    protected override object? Invoke(MethodInfo? method, object?[]? args) =>
        _answers.TryGetValue(method!.Name, out var answer)
            ? answer(args!)
            : throw new NotSupportedException(method.Name);
}
