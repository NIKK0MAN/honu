using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Security.Claims;
using System.Text.Json;
using Honu.Social;
using Jellyfin.Data;
using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Entities;
using MediaBrowser.Controller.Entities.Movies;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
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
    private readonly Film _film = new() { Id = Guid.NewGuid(), Name = "Red" };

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
    private SocialController Controller(SessionInfo? playing = null, PartyStore? parties = null) =>
        new SocialController(
            _store,
            Fake.Of<ISessionManager>(new() { ["get_Sessions"] = _ => playing == null ? [] : new[] { playing } }),
            Fake.Of<IUserManager>(new()
            {
                ["GetUsers"] = _ => new[] { _ana, _bo },
                ["GetUserById"] = a => new[] { _ana, _bo }.First(u => u.Id == (Guid)a[0]!),
            }),
            Fake.Of<ILibraryManager>(new() { ["GetItemById"] = a => (Guid)a[0]! == Guid.Empty ? throw new ArgumentException("empty")
                : (Guid)a[0]! == _film.Id ? _film : null }),
            null!,
            parties!,
            null!,
            null!)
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

    // Jellyfin's own check needs a whole server behind it.
    private sealed class Film : Movie
    {
        public bool Hidden { get; set; }

        public override bool IsVisible(User user, bool skipAllowedTagsCheck = false) => !Hidden;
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
