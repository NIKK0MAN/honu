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

    private SocialStore Store(string? path = null) => new(path, () => _now);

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
        Assert.Null(s.ReviewsOf(Film, Bo)[0].Text);
        Assert.Equal(1, s.SetReview(Bo, Show, 0, null).Stars);
        Assert.Equal(1, s.StarsBy(Bo)[Show]);

        s.DeleteReview(Ana, Film);
        Assert.Equal(new[] { Bo }, s.ReviewsOf(Film, Ana).Select(r => r.UserId));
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
    }
}
