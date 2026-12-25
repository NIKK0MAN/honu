using System;
using System.Linq;
using Honu.Social;
using Xunit;

public class PartyStoreTests
{
    private static readonly Guid Host = Guid.NewGuid();
    private static readonly Guid Mika = Guid.NewGuid();
    private static readonly Guid Ola = Guid.NewGuid();

    private DateTime _now = new(2026, 11, 30, 21, 0, 0, DateTimeKind.Utc);

    private PartyStore Store() => new(() => _now);

    [Fact]
    public void OnlyInvitedPeopleJoin()
    {
        var s = Store();
        var party = s.Start(Host, "group-1", "ep4");
        Assert.Null(s.Join(party.Id, Mika)); // not invited
        Assert.True(s.Invite(party.Id, Host, Mika));
        Assert.False(s.Invite(party.Id, Mika, Ola), "only the host invites");
        var joined = s.Join(party.Id, Mika);
        Assert.Equal("group-1", joined!.GroupId);
        Assert.Contains(Mika, joined.Members);
        Assert.DoesNotContain(Mika, joined.Invited);
        Assert.NotNull(s.Join(party.Id, Mika)); // the first answer got lost
    }

    [Fact]
    public void DeclineRemoveAndReinvite()
    {
        var s = Store();
        var party = s.Start(Host, "g", "film");
        s.Invite(party.Id, Host, Ola);
        s.Leave(party.Id, Ola); // Decline
        Assert.Empty(s.Of(Ola));
        s.Invite(party.Id, Host, Ola); // invited again
        Assert.Single(s.Of(Ola));
        s.Join(party.Id, Ola);
        Assert.False(s.Remove(party.Id, Mika, Ola), "only the host removes");
        Assert.True(s.Remove(party.Id, Host, Ola));
        Assert.Empty(s.Of(Ola));
    }

    [Fact]
    public void TheHostsCheckInKeepsItAndMovesItOn()
    {
        var s = Store();
        var party = s.Start(Host, "g", "ep4");
        _now += TimeSpan.FromSeconds(50);
        Assert.Equal("ep5", s.Of(Host, "ep5").Single().ItemId); // the next episode
        _now += TimeSpan.FromSeconds(50);
        Assert.Single(s.Of(Host));
        _now += TimeSpan.FromSeconds(61);
        s.Invite(party.Id, Host, Mika);
        Assert.Empty(s.Of(Mika)); // host gone a minute: over
        var again = s.Start(Host, "g2", "film");
        s.End(again.Id, Host);
        Assert.Empty(s.Of(Host));
    }

    [Fact]
    public void AnotherOfTheHostsDevicesDoesntKeepItOn()
    {
        var s = Store();
        s.Start(Host, "g", "film", "tv");
        _now += TimeSpan.FromSeconds(50);
        Assert.Single(s.Of(Host, device: "phone"));
        _now += TimeSpan.FromSeconds(11);
        Assert.Empty(s.Of(Host, device: "phone"));
    }
}
