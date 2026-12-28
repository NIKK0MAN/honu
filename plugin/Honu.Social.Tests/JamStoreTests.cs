using System;
using System.Linq;
using Honu.Social;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

public class JamStoreTests
{
    private const string SongA = "61616161616161616161616161616161";
    private const string SongB = "62626262626262626262626262626262";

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
        var jam = s.Start(Host, "box", guestsControl: false, State(SongA));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = new[] { SongB } }), "not in it yet");
        Assert.True(s.Join(jam.Id, Mika));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = new[] { SongB } }));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }), "add only");

        var todo = s.HostState(jam.Id, Host, State(SongA), ack: 0)!;
        var add = Assert.Single(todo);
        Assert.Equal(Mika, add.By);
        Assert.Equal(new[] { SongB }, add.ItemIds);
        // Done: the host's queue has it, and the command is gone.
        var next = new JamState { Items = new[] { new JamSong { ItemId = SongA }, new JamSong { ItemId = SongB, AddedBy = Mika } } };
        Assert.Empty(s.HostState(jam.Id, Host, next, ack: add.Seq)!);
        Assert.Equal(Mika, s.Get(jam.Id, jam.Host)!.State.Items![1].AddedBy);
        Assert.Null(s.HostState(jam.Id, Mika, next, 0)); // only the host
    }

    [Fact]
    public void AQueueThatStaysTheSameIsSaidOnce()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: false, State(SongA, SongB));
        var first = s.Get(jam.Id, Host)!.ItemsRev;
        // The host leaves it out, or an older one says it again.
        s.HostState(jam.Id, Host, new JamState { Items = null, Index = 1 }, 0);
        s.HostState(jam.Id, Host, State(SongA, SongB), 0);
        var same = s.Get(jam.Id, Host)!;
        Assert.Equal(first, same.ItemsRev);
        Assert.Equal(new[] { SongA, SongB }, same.State.Items!.Select(i => i.ItemId));
        // And the server's own check of a request lets it through.
        var services = new ServiceCollection().AddLogging();
        services.AddMvcCore().AddDataAnnotations();
        var context = new ActionContext();
        services.BuildServiceProvider().GetRequiredService<IObjectModelValidator>()
            .Validate(context, null, string.Empty, new HostStateBody { State = new JamState { Items = null } });
        Assert.True(context.ModelState.IsValid);
        s.HostState(jam.Id, Host, State(SongB), 0);
        Assert.NotEqual(first, s.Get(jam.Id, Host)!.ItemsRev);
    }

    [Fact]
    public void ControlOnlyWhenTheHostAllowsIt()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: true, State(SongA));
        s.Join(jam.Id, Mika);
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "PlayPause" }));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Volume", Volume = 40 }));
        var addOnly = s.Start(Ola, "desk", guestsControl: false, State(SongA));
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
        Assert.DoesNotContain(Mika, s.Get(jam.Id, jam.Host)!.Members);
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
        Assert.NotNull(s.Get(jam.Id, jam.Host)); // still checking in
        _now += TimeSpan.FromSeconds(20);
        Assert.Null(s.Get(jam.Id, jam.Host)); // gone a minute

        var again = s.Start(Host, "box", false, State());
        s.End(again.Id, Mika);
        Assert.NotNull(s.Get(again.Id, again.Host));
        s.End(again.Id, Host);
        Assert.Null(s.Get(again.Id, again.Host));
    }

    [Fact]
    public void ARemovedGuestNeedsANewInvite()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: true, State(SongA));
        Assert.True(s.Join(jam.Id, Mika));
        Assert.True(s.Remove(jam.Id, Host, Mika));
        Assert.False(s.Join(jam.Id, Mika));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }));
        Assert.True(s.Invite(jam.Id, Host, Mika));
        Assert.True(s.Join(jam.Id, Mika));
    }

    [Fact]
    public void OnlySoManyCommandsWait()
    {
        var s = Store();
        var jam = s.Start(Host, "box", guestsControl: true, State(SongA));
        s.Join(jam.Id, Mika);
        for (var i = 0; i < JamStore.WaitingMax; i++)
        {
            Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }));
        }

        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }));
        s.HostState(jam.Id, Host, State(SongA), ack: 10); // the host is back
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }));
    }

    [Fact]
    public void ARemovedGuestCantLookInEither()
    {
        var s = Store();
        var jam = s.Start(Host, "d", true, State(SongA));
        Assert.True(s.Join(jam.Id, Mika));
        s.Remove(jam.Id, Host, Mika);
        Assert.Null(s.Get(jam.Id, Mika));
        s.Invite(jam.Id, Host, Mika);
        Assert.NotNull(s.Get(jam.Id, Mika));
    }

    [Fact]
    public void OnlyRealSongsAndCommandsAreTaken()
    {
        var s = Store();
        var jam = s.Start(Host, "d", true, State(SongA));
        s.Join(jam.Id, Mika);
        foreach (var ids in new[] { new[] { "x&userId=1" }, new string[] { null! }, null! })
        {
            Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = ids }));
        }

        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Eject" }));
        Assert.True(State(SongA).Valid);
        Assert.False(State("../Users").Valid);
        Assert.False(new JamState { Items = new JamSong[] { null! } }.Valid);
        Assert.False(new JamState { Items = null! }.Valid);
    }

    [Fact]
    public void NobodyFillsTheServersMemory()
    {
        var id = Guid.NewGuid().ToString();
        string[] Ids(int n) => Enumerable.Repeat(id, n).ToArray();
        var s = Store();
        var jam = s.Start(Host, "d", true, State(SongA));
        s.Join(jam.Id, Mika);
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = Ids(QueueStore.SongsMax - 2) }));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = Ids(2) }));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = Ids(1) }));
        // A long queue is cut, not refused: refusing would end the jam.
        var queue = State(Ids(QueueStore.SongsMax + 1));
        Assert.True(queue.Valid);
        Assert.Equal(QueueStore.SongsMax, queue.Items!.Length);
        Assert.NotNull(s.HostState(jam.Id, Host, queue, ack: 99));
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Add", ItemIds = Ids(1) }));
        Assert.True(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next" }));
        // The parser takes an id with any number of spaces round it.
        var padded = new string(' ', 100_000) + id;
        Assert.False(State(padded).Valid);
        Assert.False(s.Command(jam.Id, Mika, new JamCommand { Kind = "Next", ItemIds = [padded] }));

        var queues = new QueueStore();
        Assert.True(queues.Set(Mika, new QueueBody { DeviceId = "d", ItemIds = Ids(1) }));
        Assert.False(queues.Set(Mika, new QueueBody { DeviceId = "d", ItemIds = [new string('x', 1000)] }));
        Assert.False(queues.Set(Mika, new QueueBody { DeviceId = "d", ItemIds = [padded] }));
        Assert.False(queues.Set(Mika, new QueueBody { DeviceId = "d", ItemIds = [null!] }));
        Assert.False(queues.Set(Mika, new QueueBody { DeviceId = new string('x', 1000), ItemIds = [] }));
        queues.Forget(Mika);
        Assert.Empty(queues.Of(Mika));
    }
}
