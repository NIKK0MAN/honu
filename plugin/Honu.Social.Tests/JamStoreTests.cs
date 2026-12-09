using System;
using System.Linq;
using Honu.Social;
using Xunit;

public class JamStoreTests
{
    private static readonly Guid Host = Guid.NewGuid();
    private static readonly Guid Mika = Guid.NewGuid();
    private static readonly Guid Ola = Guid.NewGuid();

    private DateTime _now = new(2026, 11, 30, 20, 0, 0, DateTimeKind.Utc);

    private JamStore Store() => new(() => _now);

    private static JamState State(params string[] ids) =>
        new() { Items = ids.Select(i => new JamSong { ItemId = i }).ToArray(), Playing = true };

    [Fact]
    public void GuestsAddSongsForTheHostToPickUp()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: false, State("a"));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = new[] { "b" } }), "not in it yet");
        Assert.True(s.Join(jam.Id, Mika));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = new[] { "b" } }));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }), "add only");

        var todo = s.HostState(jam.Id, Host, State("a"), ack: 0)!;
        var add = Assert.Single(todo);
        Assert.Equal(Mika, add.By);
        Assert.Equal(new[] { "b" }, add.ItemIds);
        // Done: the host's queue has it, and the command is gone.
        var next = new JamState { Items = new[] { new JamSong { ItemId = "a" }, new JamSong { ItemId = "b", AddedBy = Mika } } };
        Assert.Empty(s.HostState(jam.Id, Host, next, ack: add.Seq)!);
        Assert.Equal(Mika, s.Get(jam.Id)!.State.Items[1].AddedBy);
        Assert.Null(s.HostState(jam.Id, Mika, next, 0)); // only the host
    }

    [Fact]
    public void ControlOnlyWhenTheHostAllowsIt()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: true, State("a"));
        s.Join(jam.Id, Mika);
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "PlayPause" }));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Move", From = 2, To = 1 }));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Volume", Volume = 40 }));
        var addOnly = s.Start(Ola, "desk", guestsControl: false, State("a"));
        s.Join(addOnly.Id, Mika);
        Assert.False(s.Command(addOnly.Id, Mika, new JamCommand { Kind = "Volume", Volume = 40 }), "add only");
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add" }), "nothing to add");
    }

    [Fact]
    public void InvitesRemovalsAndOneJamAtATime()
    {
        var s = Store();
        var jam = s.Start(Host, "box", false, State());
        Assert.True(s.Invite(jam.Id, Host, Ola));
        Assert.False(s.Invite(jam.Id, Mika, Ola), "only the host invites");
        Assert.Single(s.Of(Ola));
        s.Leave(jam.Id, Ola); // Not now
        Assert.Empty(s.Of(Ola));

        s.Join(jam.Id, Mika);
        var other = s.Start(Ola, "mac", false, State());
        s.Join(other.Id, Mika);
        Assert.DoesNotContain(Mika, s.Get(jam.Id)!.Members);
        Assert.True(s.Remove(other.Id, Ola, Mika));
        Assert.Empty(s.Of(Mika));
    }

    [Fact]
    public void EndsWhenTheHostEndsItOrGoesAway()
    {
        var s = Store();
        var jam = s.Start(Host, "box", false, State());
        _now += TimeSpan.FromSeconds(50);
        s.HostState(jam.Id, Host, State(), 0);
        _now += TimeSpan.FromSeconds(50);
        Assert.NotNull(s.Get(jam.Id)); // still checking in
        _now += TimeSpan.FromSeconds(20);
        Assert.Null(s.Get(jam.Id)); // gone a minute

        var again = s.Start(Host, "box", false, State());
        s.End(again.Id, Mika);
        Assert.NotNull(s.Get(again.Id));
        s.End(again.Id, Host);
        Assert.Null(s.Get(again.Id));
    }
}
