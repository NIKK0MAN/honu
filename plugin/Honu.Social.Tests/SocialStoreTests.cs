using System;
using System.IO;
using System.Linq;
using Honu.Social;
using Xunit;

public class SocialStoreTests
{
    private static readonly Guid Ana = Guid.NewGuid();
    private static readonly Guid Bo = Guid.NewGuid();
    private static readonly Guid Film = Guid.NewGuid();
    private static readonly Guid Show = Guid.NewGuid();

    private DateTime _now = new(2026, 11, 25, 20, 0, 0, DateTimeKind.Utc);

    // Ana and Bo have opened Honu before.
    private SocialStore Store(string? path = null)
    {
        var s = new SocialStore(path, () => _now);
        foreach (var user in new[] { Ana, Bo })
        {
            s.CheckIn(user, idle: false);
            s.CheckOut(user);
        }

        return s;
    }

    [Fact]
    public void OnlineWhileCheckingInOrUsingJellyfin()
    {
        var s = Store();
        Assert.Equal("offline", s.Shown(Ana, null, false));
        s.CheckIn(Ana, idle: false);
        Assert.Equal("online", s.Shown(Ana, null, false));
        _now += TimeSpan.FromMinutes(1);
        Assert.Equal("offline", s.Shown(Ana, null, false));
        Assert.Equal("online", s.Shown(Ana, _now.AddMinutes(-2), false)); // another Jellyfin app
        s.CheckIn(Ana, idle: false);
        s.CheckOut(Ana); // switched profile
        Assert.Equal("offline", s.Shown(Ana, null, false));
    }

    [Fact]
    public void IdleIsAwayUnlessPlaying()
    {
        var s = Store();
        s.CheckIn(Ana, idle: true);
        Assert.Equal("away", s.Shown(Ana, null, false));
        Assert.Equal("online", s.Shown(Ana, null, true));
        s.SetStatus(Ana, Status.Dnd);
        Assert.Equal("dnd", s.Shown(Ana, null, true));
    }

    [Fact]
    public void InvisibleLeaksNothing()
    {
        var s = Store();
        s.SetStatus(Ana, Status.Invisible);
        s.CheckIn(Ana, idle: false);
        Assert.Equal("offline", s.Shown(Ana, _now, playing: true));

        // Watching while Invisible is never logged, so it can't show later.
        s.Started(Ana, Film);
        s.SetStatus(Ana, Status.Online);
        Assert.Empty(s.Recent(Bo, _ => true));

        // Logged while visible, hidden again while Invisible.
        s.Started(Ana, Show);
        Assert.Single(s.Recent(Bo, _ => true));
        s.SetStatus(Ana, Status.Invisible);
        Assert.Empty(s.Recent(Bo, _ => true));
    }

    [Fact]
    public void RecentGroupsByTitleNewestFirstWithoutYouOrHiddenItems()
    {
        var s = Store();
        s.Started(Ana, Film);
        _now += TimeSpan.FromMinutes(5);
        s.Started(Bo, Show);
        _now += TimeSpan.FromMinutes(5);
        s.Started(Bo, Film);

        var forAna = s.Recent(Ana, _ => true);
        Assert.Equal(new[] { Film, Show }, forAna.Select(r => r.ItemId));
        Assert.Equal(new[] { Bo }, forAna[0].UserIds);

        Assert.Equal(new[] { Show }, s.Recent(Ana, id => id != Film).Select(r => r.ItemId));
        Assert.Empty(s.Recent(Ana, _ => true, counts: _ => false)); // disabled or deleted accounts

        _now += SocialStore.LogAge + TimeSpan.FromMinutes(1);
        Assert.Empty(s.Recent(Ana, _ => true));
    }

    [Fact]
    public void AFriendsRecentIsTheirsNewestFirstAndHiddenWhileInvisible()
    {
        var s = Store();
        s.Started(Ana, Film);
        _now += TimeSpan.FromMinutes(5);
        s.Started(Ana, Show);
        s.Started(Bo, Film);
        Assert.Equal(new[] { Show, Film }, s.RecentOf(Ana, _ => true));
        Assert.Equal(new[] { Film }, s.RecentOf(Ana, id => id != Show));
        s.SetStatus(Ana, Status.Invisible);
        Assert.Empty(s.RecentOf(Ana, _ => true));
    }

    [Fact]
    public void ABookOpenInHonuIsReadingAndRecentlyRead()
    {
        var s = Store();
        var book = Guid.NewGuid();

        // While Honu checks in with the book open, even idle: reading,
        // active, and logged once as read (not as watched).
        s.CheckIn(Ana, idle: true, reading: book);
        s.CheckIn(Ana, idle: true, reading: book);
        Assert.Equal(book, s.ReadingOf(Ana));
        Assert.Equal("online", s.Shown(Ana, null, false));
        Assert.Equal(new[] { book }, s.RecentOf(Ana, _ => true, Kind.Read));
        Assert.Empty(s.RecentOf(Ana, _ => true, Kind.Watch));
        Assert.Empty(s.Recent(Bo, _ => true));

        // Closed: no longer reading, still recently read.
        s.CheckIn(Ana, idle: false);
        Assert.Null(s.ReadingOf(Ana));
        Assert.Single(s.RecentOf(Ana, _ => true, Kind.Read));

        // Albums are their own list too.
        s.Started(Ana, Film, Kind.Listen);
        Assert.Equal(new[] { Film }, s.RecentOf(Ana, _ => true, Kind.Listen));
    }

    [Fact]
    public void SomeoneWhoNeverOpenedHonuSharesNothing()
    {
        var s = Store();
        var cy = Guid.NewGuid();
        s.Started(cy, Film); // in another Jellyfin app
        Assert.Equal("offline", s.Shown(cy, _now, playing: true));

        // From when they open it, not what came before.
        s.CheckIn(cy, idle: false);
        Assert.Equal("online", s.Shown(cy, null, false));
        Assert.Empty(s.Recent(Bo, _ => true));
        s.Started(cy, Show);
        Assert.Single(s.Recent(Bo, _ => true));
    }

    [Fact]
    public void HonuOpenInTwoPlacesIsOnePerson()
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + "/HonuSocial.json");
        var s = Store(path);
        var book = Guid.NewGuid();
        s.CheckIn(Ana, idle: false, reading: book, device: "mac");
        File.Delete(path);
        for (var i = 0; i < 4; i++)
        {
            s.CheckIn(Ana, idle: true, device: "tv");
            Assert.Equal(book, s.ReadingOf(Ana));
            Assert.Equal("online", s.Shown(Ana, null, false));
            s.CheckIn(Ana, idle: false, reading: book, device: "mac");
        }

        Assert.False(File.Exists(path), "a check-in with nothing new isn't saved");
        s.CheckOut(Ana, "mac");
        Assert.Equal("away", s.Shown(Ana, null, false)); // the TV, idle
        s.CheckOut(Ana, "tv");
        Assert.Equal("offline", s.Shown(Ana, null, false));
    }

    [Fact]
    public void OnePersonsLogNeverPushesOutAnothers()
    {
        var s = Store();
        s.Started(Bo, Film);
        for (var i = 0; i < SocialStore.LogMax + 50; i++)
        {
            s.Started(Ana, Guid.NewGuid());
        }

        _now += TimeSpan.FromSeconds(1);
        s.Started(Ana, Show);
        Assert.Equal(new[] { Film }, s.RecentOf(Bo, _ => true));
        Assert.Equal(SocialStore.LogMax, s.RecentOf(Ana, _ => true, limit: 5000).Count);
        Assert.Equal(Show, s.RecentOf(Ana, _ => true)[0]);
    }

    [Fact]
    public void AFileFromBeforeKnowsWhoUsedHonu()
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + "/HonuSocial.json");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var cy = Guid.NewGuid();
        File.WriteAllText(path, $$"""
            {"Statuses":{"{{Ana}}":"Online"},"Reviews":[],"Log":[
            {"UserId":"{{Ana}}","ItemId":"{{Film}}","At":"2026-11-25T19:00:00Z","Kind":"Watch"},
            {"UserId":"{{cy}}","ItemId":"{{Show}}","At":"2026-11-25T19:00:00Z","Kind":"Watch"}]}
            """);
        var s = new SocialStore(path, () => _now);
        Assert.False(s.Hidden(Ana));
        Assert.True(s.Hidden(cy));
        Assert.Equal(new[] { Film }, s.Recent(Bo, _ => true).Select(r => r.ItemId));
    }

    [Fact]
    public void QueuesAreKeptForTheLatestDevicesOnly()
    {
        var q = new QueueStore();
        for (var i = 0; i < QueueStore.DevicesMax + 5; i++)
        {
            Assert.True(q.Set(Ana, new QueueBody { DeviceId = $"d{i}" }));
        }

        Assert.Equal(QueueStore.DevicesMax, q.Of(Ana).Count);
        Assert.DoesNotContain(q.Of(Ana), x => x.DeviceId == "d0");
        Assert.Empty(q.Of(Bo));
        Assert.False(q.Set(Bo, new QueueBody { DeviceId = "d", ItemIds = new string[QueueStore.SongsMax + 1] }));
    }

    [Fact]
    public void OneReviewEachYoursFirstStarsOutOfTen()
    {
        var s = Store();
        s.SetReview(Bo, Film, 3, "Fine.");
        _now += TimeSpan.FromMinutes(1);
        s.SetReview(Ana, Film, 4.3, "  Quietly devastating.  ");
        _now += TimeSpan.FromMinutes(1);
        s.SetReview(Ana, Film, 12, new string('x', 400)); // replaces hers

        var forAna = s.ReviewsOf(Film, Ana);
        Assert.Equal(new[] { Ana, Bo }, forAna.Select(r => r.UserId));
        Assert.Equal(10, forAna[0].Stars);
        Assert.Equal(SocialStore.ReviewMax, forAna[0].Text!.Length);
        Assert.Equal(new[] { Bo, Ana }, s.ReviewsOf(Film, Bo).Select(r => r.UserId));
        Assert.Equal(4, s.SetReview(Bo, Film, 4.3, "").Stars);

        // "NaN" once stopped every later save.
        Assert.Equal(1, s.SetReview(Bo, Film, double.NaN, null).Stars);
        Assert.Null(s.ReviewsOf(Film, Bo)[0].Text);
        Assert.Equal(1, s.SetReview(Bo, Show, 0, null).Stars);
        Assert.Equal(1, s.StarsBy(Bo)[Show]);

        // Cut before an emoji that crosses the limit, not through it.
        Assert.Equal(SocialStore.ReviewMax - 1, s.SetReview(Bo, Show, 5, new string('x', 279) + "\U0001F600").Text!.Length);

        s.DeleteReview(Ana, Film);
        Assert.Equal(new[] { Bo }, s.ReviewsOf(Film, Ana).Select(r => r.UserId));
    }

    [Fact]
    public void OnlyARealReviewCanBeReported()
    {
        var s = Store();
        Assert.False(s.AddReport(Bo, Ana, Film));
        s.SetReview(Ana, Film, 4, "Good");
        Assert.True(s.AddReport(Bo, Ana, Film));
        Assert.False(s.AddReport(Bo, Ana, Film));
        Assert.True(s.AddReport(Bo, Ana, null)); // the person
    }

    [Fact]
    public void ReportsCantFloodTheAdmin()
    {
        var now = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        var s = new SocialStore(null, () => now);
        // One rewrites a review, the other reports it anew each time.
        for (var i = 0; i < SocialStore.AlertsMax; i++)
        {
            Assert.False(s.AlertsFull(Bo));
            s.SetReview(Ana, Film, 4, "Good " + i);
            Assert.True(s.AddReport(Bo, Ana, Film));
            now = now.AddMinutes(1);
        }

        Assert.True(s.AlertsFull(Bo));
        Assert.False(s.AlertsFull(Ana));
        now = now.AddDays(1);
        Assert.False(s.AlertsFull(Bo));
    }

    [Fact]
    public void ADeletedAccountLeavesNothing()
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + "/HonuSocial.json");
        var s = Store(path);
        s.SetStatus(Ana, Status.Away);
        s.CheckIn(Ana, false);
        s.Started(Ana, Film);
        s.SetReview(Ana, Film, 4, "Good");
        s.AddReport(Bo, Ana, Film);
        s.Block(Ana, Bo, true);
        s.Block(Bo, Ana, true);
        Assert.Contains(Ana.ToString(), File.ReadAllText(path));
        s.Forget(Ana);
        Assert.DoesNotContain(Ana.ToString(), File.ReadAllText(path));
    }

    [Fact]
    public void StatusesAndLogSurviveARestart()
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + "/HonuSocial.json");
        var s = Store(path);
        s.SetStatus(Ana, Status.Away);
        s.Started(Ana, Film);
        s.SetReview(Ana, Film, 4, "Good");
        var again = Store(path);
        Assert.Equal("Good", again.ReviewsOf(Film, Ana).Single().Text);
        Assert.Equal(Status.Away, again.StatusOf(Ana));
        Assert.Single(again.Recent(Bo, _ => true));
        File.WriteAllText(path, "{ broken");
        Assert.Equal(Status.Online, Store(path).StatusOf(Ana));
        // Started over, but what it held is kept aside, even once it saves again.
        Store(path).SetStatus(Ana, Status.Dnd);
        var aside = Directory.GetFiles(Path.GetDirectoryName(path)!, "*.damaged-*").Single();
        Assert.Equal("{ broken", File.ReadAllText(aside));
    }
}
