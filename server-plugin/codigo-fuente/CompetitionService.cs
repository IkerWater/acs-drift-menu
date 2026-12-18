using AssettoServer.Network.Tcp;
using AssettoServer.Server;
using AssettoServer.Server.Configuration;
using AssettoServer.Shared.Network.Packets.Outgoing;
using Microsoft.Extensions.Hosting;
using Serilog;

namespace AcsDriftServerPlugin;

/// <summary>
/// Competición de drift dirigida por un juez desde el menú ClippingPoint: inscripción, clasificación
/// (dos pasadas puntuadas de 0 a 100), cuadro de eliminación directa con batallas, OMT, 3.er puesto y podio.
/// El servidor es la autoridad: las acciones llegan por ACP_CompAction, los avisos salen por ACP_CompNotice
/// y el estado completo se lee en GET /comp/state. Vive en memoria: un reinicio del servidor la borra
/// (por eso AcsDriftServerPlugin no deja votar circuito ni cambiar de preset con una competición activa).
/// La lógica pura (ranking, sembrado, avance) está en CompetitionLogic.
/// </summary>
public class CompetitionService : BackgroundService
{
    // Fases (/comp/state.phase)
    private const int PhaseNone = 0;
    private const int PhaseRegistration = 1;
    private const int PhaseQualifying = 2;
    private const int PhaseBracket = 3;
    private const int PhaseFinished = 4;
    private static readonly string[] PhaseNames = { "none", "registration", "qualifying", "bracket", "finished" };

    // ACP_CompAction.action
    private const byte ActCreate = 1;
    private const byte ActJoin = 2;
    private const byte ActDecline = 3;      // rechazar la invitación, o salir si ya estaba inscrito
    private const byte ActRemove = 4;
    private const byte ActStartQualifying = 5;
    private const byte ActCall = 6;
    private const byte ActScore = 7;
    private const byte ActGo = 8;
    private const byte ActTieUp = 9;
    private const byte ActCloseQualifying = 10;
    private const byte ActCallBattle = 11;
    private const byte ActWinner = 12;
    private const byte ActOmt = 13;
    private const byte ActCancel = 14;
    private const byte ActClose = 15;
    private const byte ActTakeOver = 16;

    // ACP_CompNotice.kind
    private const byte NInvite = 1;
    private const byte NQualifyingStarted = 2;
    private const byte NCalled = 3;          // a = piloto llamado a la salida (clasificación)
    private const byte NGo = 4;              // a, b = pilotos que salen; value = ms hasta el GO
    private const byte NScore = 5;           // a = piloto, b = pasada, value = puntos ×10
    private const byte NBracketReady = 6;
    private const byte NBattleCalled = 7;    // a = lidera la 1.ª pasada, b = persigue
    private const byte NBattleWinner = 8;    // a gana a b
    private const byte NOmt = 9;             // a, b; value = número de OMT de la batalla
    private const byte NPodium = 10;
    private const byte NCancelled = 11;
    private const byte NError = 12;          // solo a quien hizo la acción; value = código
    private const byte NJoined = 13;         // a
    private const byte NLeft = 14;           // a (se fue o lo quitó el juez)
    private const byte NJudgeChanged = 15;
    private const byte NTieBreak = 16;       // el juez pone a a por delante de b (empate)

    // Códigos de error (NError.value)
    private const ushort ErrNotAdmin = 1;
    private const ushort ErrNotJudge = 2;
    private const ushort ErrPhase = 3;
    private const ushort ErrNotFound = 4;
    private const ushort ErrInvalid = 5;
    private const ushort ErrExists = 6;
    private const ushort ErrNotReady = 7;
    private const ushort ErrThirdFirst = 8;
    private const ushort ErrScoresMissing = 9;
    private const ushort ErrSize = 10;
    private const ushort ErrJudgeOnline = 11;
    private const ushort ErrFull = 12;
    private const ushort ErrNotEnough = 13;
    private const ushort ErrJudgeCannotJoin = 14;

    // Margen hasta que empieza la cuenta atrás + 3-2-1 (el menú enciende una luz por segundo).
    private const ushort StartLeadMs = 4000;
    private const int MaxEntrants = 64;
    private const int MaxJudges = 3; // de momento solo se usa 1 (el que crea la competición)
    private const ushort ClearScore = 0xFFFF;
    private const string Tag = "[Comp]";

    private readonly EntryCarManager _entryCarManager;
    // Lazy: AcsDriftServerPlugin también depende de este servicio (evita la dependencia circular).
    private readonly Lazy<AcsDriftServerPlugin> _plugin;
    private readonly object _lock = new();

    private int _phase = PhaseNone;
    private int _compId;
    private int _version;
    private readonly List<(ulong Guid, string Name)> _judges = new();
    private readonly List<CompEntrant> _entrants = new();
    private readonly HashSet<ulong> _declined = new();
    private byte _nextEntrantId = 1;
    private CompBracket? _bracket;
    private byte _calledEntrant;   // clasificación: piloto llamado a la salida
    private byte _calledBattle;    // cuadro: batalla llamada

    public CompetitionService(ACServerConfiguration serverConfig,
        EntryCarManager entryCarManager,
        Lazy<AcsDriftServerPlugin> plugin,
        CSPClientMessageTypeManager clientMessageTypeManager)
    {
        _entryCarManager = entryCarManager;
        _plugin = plugin;
        if (serverConfig.Extra.EnableClientMessages)
            clientMessageTypeManager.RegisterOnlineEvent<CompActionPacket>(OnAction);
    }

    // No hay bucle: todo ocurre al llegar acciones. Es un servicio alojado solo para que se cree
    // (y registre su evento) al arrancar, como GhostService.
    protected override Task ExecuteAsync(CancellationToken stoppingToken) => Task.CompletedTask;

    /// <summary>Hay una competición en marcha (sin terminar). Sin lock: lo consulta AcsDriftServerPlugin con el suyo tomado.</summary>
    public bool IsActive => Volatile.Read(ref _phase) is PhaseRegistration or PhaseQualifying or PhaseBracket;

    // ------------------------------------------------------------------ utilidades
    private static void Send(ACTcpClient client, string message) => client.SendChatMessage($"{Tag} {message}");
    private void Broadcast(string message) => _entryCarManager.BroadcastChat($"{Tag} {message}");

    private IEnumerable<ACTcpClient> ConnectedClients()
        => _entryCarManager.ConnectedCars.Values.Select(c => c.Client).OfType<ACTcpClient>();

    // Cliente conectado ahora mismo con ese GUID (las reconexiones cambian el SessionId, el GUID no).
    private ACTcpClient? ClientOf(ulong guid) => ConnectedClients().FirstOrDefault(c => c.Guid == guid);

    private int SessionOf(ulong guid) => ClientOf(guid) is { } c ? c.SessionId : -1;

    private void Notice(byte kind, byte a = 0, byte b = 0, ushort value = 0)
    {
        try { _entryCarManager.BroadcastPacket(new CompNoticePacket { Kind = kind, A = a, B = b, Value = value }); }
        catch (Exception ex) { Log.Debug(ex, "ClippingPoint Server: could not broadcast competition notice {Kind}", kind); }
    }

    private static void Fail(ACTcpClient client, ushort code, string message)
    {
        try { client.SendPacket(new CompNoticePacket { Kind = NError, Value = code }); }
        catch (Exception ex) { Log.Debug(ex, "ClippingPoint Server: could not send competition error to {Name}", client.Name); }
        Send(client, message);
    }

    private void Changed() => _version++;

    private void SetPhase(int phase) => Volatile.Write(ref _phase, phase);

    private void Reset()
    {
        SetPhase(PhaseNone);
        _judges.Clear();
        _entrants.Clear();
        _declined.Clear();
        _nextEntrantId = 1;
        _bracket = null;
        _calledEntrant = 0;
        _calledBattle = 0;
    }

    private bool IsJudge(ACTcpClient client) => client.IsAdministrator && _judges.Any(j => j.Guid == client.Guid);

    private CompEntrant? Entrant(byte id) => id == 0 ? null : _entrants.FirstOrDefault(e => e.Id == id);
    private CompEntrant? EntrantOf(ACTcpClient client) => _entrants.FirstOrDefault(e => e.Guid == client.Guid);
    private string NameOf(byte id) => Entrant(id)?.Name ?? "?";
    private CompBattle? Battle(byte id) => _bracket?.Battles.FirstOrDefault(b => b.Id == id);
    private int SeedOf(byte id)
    {
        var seed = Entrant(id)?.Seed ?? 0;
        return seed > 0 ? seed : int.MaxValue;
    }
    private static string Points(int score) => (score / 10.0).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture);

    // ------------------------------------------------------------------ acciones (online event)
    private void OnAction(ACTcpClient client, CompActionPacket packet)
    {
        try
        {
            lock (_lock)
            {
                var before = _version;
                Handle(client, packet);
                if (_version != before)
                    Log.Debug("ClippingPoint Server: competition action {Action} by {Name} -> v{Version}", packet.Action, client.Name, _version);
            }
        }
        catch (Exception ex)
        {
            Log.Error(ex, "ClippingPoint Server: competition action {Action} by {Name} failed", packet.Action, client.Name);
        }
    }

    // con _lock tomado
    private void Handle(ACTcpClient client, CompActionPacket p)
    {
        switch (p.Action)
        {
            case ActCreate: Create(client); return;
            case ActJoin: Join(client); return;
            case ActDecline: Decline(client); return;
            case ActTakeOver: TakeOver(client); return;
        }

        // El resto son acciones de juez.
        if (!IsJudge(client)) { Fail(client, ErrNotJudge, "Only the judge of the competition can do that."); return; }
        switch (p.Action)
        {
            case ActRemove: Remove(client, p.Target); break;
            case ActStartQualifying: StartQualifying(client); break;
            case ActCall: Call(client, p.Target); break;
            case ActScore: Score(client, p.Target, p.Extra, p.Value); break;
            case ActGo: Go(client); break;
            case ActTieUp: TieUp(client, p.Target); break;
            case ActCloseQualifying: CloseQualifying(client, p.Value, p.Extra == 1); break;
            case ActCallBattle: CallBattle(client, p.Target); break;
            case ActWinner: Winner(client, p.Target, p.Extra); break;
            case ActOmt: Omt(client, p.Target); break;
            case ActCancel: Cancel(client); break;
            case ActClose: Close(client); break;
            default: Fail(client, ErrInvalid, "Unknown competition action."); break;
        }
    }

    private bool InPhase(ACTcpClient client, params int[] phases)
    {
        if (phases.Contains(_phase)) return true;
        Fail(client, ErrPhase, "That is not possible at this stage of the competition.");
        return false;
    }

    private void Create(ACTcpClient client)
    {
        if (!client.IsAdministrator) { Fail(client, ErrNotAdmin, "This action requires administrator privileges."); return; }
        if (IsActive) { Fail(client, ErrExists, "A competition is already running."); return; }
        if (_plugin.Value.ChangePending) { Fail(client, ErrPhase, "A track or preset change is in progress."); return; }
        Reset();
        _compId++;
        _judges.Add((client.Guid, client.Name ?? "?"));
        SetPhase(PhaseRegistration);
        Changed();
        Notice(NInvite);
        Broadcast($"{client.Name} has opened a drift competition. Join it from the ClippingPoint menu.");
        Log.Information("ClippingPoint Server: competition {Id} created by {Name}", _compId, client.Name);
    }

    private void Join(ACTcpClient client)
    {
        if (!InPhase(client, PhaseRegistration)) return;
        if (_judges.Any(j => j.Guid == client.Guid)) { Fail(client, ErrJudgeCannotJoin, "The judge cannot compete."); return; }
        if (EntrantOf(client) != null) return; // ya inscrito: nada que hacer
        if (_entrants.Count >= MaxEntrants || _nextEntrantId == byte.MaxValue) { Fail(client, ErrFull, "The competition is full."); return; }
        var e = new CompEntrant { Id = _nextEntrantId++, Guid = client.Guid, Name = client.Name ?? "?" };
        e.TieOrder = e.Id;
        _entrants.Add(e);
        _declined.Remove(client.Guid);
        Changed();
        Notice(NJoined, e.Id);
    }

    private void Decline(ACTcpClient client)
    {
        var e = EntrantOf(client);
        if (e != null && _phase == PhaseRegistration)
        {
            _entrants.Remove(e);
            Changed();
            Notice(NLeft, e.Id);
            return;
        }
        if (_phase == PhaseNone || !_declined.Add(client.Guid)) return;
        Changed();
    }

    private void TakeOver(ACTcpClient client)
    {
        if (!client.IsAdministrator) { Fail(client, ErrNotAdmin, "This action requires administrator privileges."); return; }
        if (_phase == PhaseNone) { Fail(client, ErrPhase, "There is no competition."); return; }
        if (_judges.Any(j => j.Guid == client.Guid)) return;
        // Un juez que se ha reconectado sin volver a hacer /admin no puede juzgar: cuenta como ausente.
        if (_judges.Any(j => ClientOf(j.Guid) is { IsAdministrator: true })) { Fail(client, ErrJudgeOnline, "The judge is still connected."); return; }
        if (EntrantOf(client) != null) { Fail(client, ErrJudgeCannotJoin, "A driver of the competition cannot be its judge."); return; }
        _judges.Clear();
        _judges.Add((client.Guid, client.Name ?? "?"));
        Changed();
        Notice(NJudgeChanged);
        Broadcast($"{client.Name} is now the judge of the competition.");
    }

    private void Remove(ACTcpClient client, byte id)
    {
        if (!InPhase(client, PhaseRegistration, PhaseQualifying)) return;
        var e = Entrant(id);
        if (e == null) { Fail(client, ErrNotFound, "That driver is not in the competition."); return; }
        _entrants.Remove(e);
        if (_calledEntrant == id) _calledEntrant = 0;
        Changed();
        Notice(NLeft, id);
    }

    private void StartQualifying(ACTcpClient client)
    {
        if (!InPhase(client, PhaseRegistration)) return;
        if (_entrants.Count < CompetitionLogic.MinEntrants) { Fail(client, ErrNotEnough, "At least 2 drivers are needed."); return; }
        SetPhase(PhaseQualifying);
        Changed();
        Notice(NQualifyingStarted);
        Broadcast($"Qualifying has started with {_entrants.Count} drivers.");
    }

    private void Call(ACTcpClient client, byte id)
    {
        if (!InPhase(client, PhaseQualifying)) return;
        if (Entrant(id) == null) { Fail(client, ErrNotFound, "That driver is not in the competition."); return; }
        _calledEntrant = id;
        Changed();
        Notice(NCalled, id);
    }

    private void Score(ACTcpClient client, byte id, byte run, ushort value)
    {
        if (!InPhase(client, PhaseQualifying)) return;
        var e = Entrant(id);
        if (e == null) { Fail(client, ErrNotFound, "That driver is not in the competition."); return; }
        if ((run != 1 && run != 2) || (value > 1000 && value != ClearScore)) { Fail(client, ErrInvalid, "Scores go from 0 to 100."); return; }
        var score = value == ClearScore ? -1 : value;
        if (run == 1) e.Q1 = score; else e.Q2 = score;
        Changed();
        if (score >= 0) Notice(NScore, id, run, value);
    }

    private void Go(ACTcpClient client)
    {
        byte a = 0, b = 0;
        if (_phase == PhaseQualifying && _calledEntrant != 0)
            a = _calledEntrant;
        else if (_phase == PhaseBracket && Battle(_calledBattle) is { } battle)
        {
            a = CompetitionLogic.Leader(battle, SeedOf);
            b = a == battle.A ? battle.B : battle.A;
        }
        if (a == 0) { Fail(client, ErrNotReady, "Call a driver or a battle to the start line first."); return; }
        Notice(NGo, a, b, StartLeadMs);
    }

    private void TieUp(ACTcpClient client, byte id)
    {
        if (!InPhase(client, PhaseQualifying)) return;
        var e = Entrant(id);
        if (e == null) { Fail(client, ErrNotFound, "That driver is not in the competition."); return; }
        var ranked = CompetitionLogic.Rank(_entrants);
        var i = ranked.IndexOf(e);
        var above = i > 0 ? ranked[i - 1] : null;
        if (above == null || !CompetitionLogic.MoveUp(ranked, e)) { Fail(client, ErrInvalid, "Only tied drivers can be reordered."); return; }
        Changed();
        Notice(NTieBreak, e.Id, above.Id);
    }

    private void CloseQualifying(ACTcpClient client, int size, bool byes)
    {
        if (!InPhase(client, PhaseQualifying)) return;
        if (_entrants.Any(e => !e.Complete)) { Fail(client, ErrScoresMissing, "Every driver needs both qualifying scores."); return; }
        var error = CompetitionLogic.ValidateSize(size, _entrants.Count, byes);
        if (error != null) { Fail(client, ErrSize, error); return; }
        _bracket = CompetitionLogic.Build(CompetitionLogic.Rank(_entrants), size, byes);
        _calledEntrant = 0;
        SetPhase(PhaseBracket);
        Changed();
        Notice(NBracketReady);
        Broadcast($"Qualifying closed: Top {size} bracket ready.");
        Log.Information("ClippingPoint Server: competition {Id} bracket of {Size} (byes={Byes})", _compId, size, byes);
    }

    private void CallBattle(ACTcpClient client, byte id)
    {
        if (!InPhase(client, PhaseBracket)) return;
        var battle = Battle(id);
        if (battle == null || !battle.Ready) { Fail(client, ErrNotReady, "That battle is not ready."); return; }
        if (CompetitionLogic.Blocked(_bracket!, battle)) { Fail(client, ErrThirdFirst, "Run the battle for 3rd place before the final."); return; }
        _calledBattle = id;
        Changed();
        var leader = CompetitionLogic.Leader(battle, SeedOf);
        Notice(NBattleCalled, leader, leader == battle.A ? battle.B : battle.A);
    }

    private void Winner(ACTcpClient client, byte id, byte side)
    {
        if (!InPhase(client, PhaseBracket)) return;
        var battle = Battle(id);
        if (battle == null) { Fail(client, ErrNotFound, "That battle does not exist."); return; }
        var winner = side == 0 ? battle.A : battle.B;
        var error = CompetitionLogic.Decide(_bracket!, battle, winner);
        if (error != null)
        {
            Fail(client, CompetitionLogic.Blocked(_bracket!, battle) ? ErrThirdFirst : ErrNotReady, error);
            return;
        }
        if (_calledBattle == id) _calledBattle = 0;
        Changed();
        Notice(NBattleWinner, winner, battle.Loser);
        Broadcast($"{NameOf(winner)} beats {NameOf(battle.Loser)}.");

        if (!_bracket!.Finished) return;
        SetPhase(PhaseFinished);
        Changed();
        Notice(NPodium);
        var third = _bracket.ThirdPlace;
        Broadcast($"Podium: 1st {NameOf(_bracket.Final.Winner)}, 2nd {NameOf(_bracket.Final.Loser)}" +
                  (third != 0 ? $", 3rd {NameOf(third)}." : "."));
        Log.Information("ClippingPoint Server: competition {Id} finished", _compId);
    }

    private void Omt(ACTcpClient client, byte id)
    {
        if (!InPhase(client, PhaseBracket)) return;
        var battle = Battle(id);
        if (battle == null || !battle.Ready) { Fail(client, ErrNotReady, "That battle is not ready."); return; }
        battle.Omt++;
        Changed();
        var leader = CompetitionLogic.Leader(battle, SeedOf);
        Notice(NOmt, leader, leader == battle.A ? battle.B : battle.A, (ushort)battle.Omt);
        Broadcast($"One More Time: {NameOf(battle.A)} vs {NameOf(battle.B)}.");
    }

    private void Cancel(ACTcpClient client)
    {
        if (_phase == PhaseNone) return;
        Reset();
        Changed();
        Notice(NCancelled);
        Broadcast($"The competition was cancelled by {client.Name}.");
        Log.Information("ClippingPoint Server: competition {Id} cancelled by {Name}", _compId, client.Name);
    }

    private void Close(ACTcpClient client)
    {
        if (!InPhase(client, PhaseFinished)) return;
        Reset();
        Changed();
    }

    // ------------------------------------------------------------------ estado para el menú (HTTP)
    // Sin null dentro de listas (el JSON de CSP deja huecos en las tablas de Lua): 0 = nadie, -1 = sin puntuar
    // o desconectado. Los campos sessionId sirven para que cada menú se reconozca (ac.getCar(0).sessionID).
    internal object GetState()
    {
        lock (_lock)
        {
            var ranked = CompetitionLogic.Rank(_entrants);
            var b = _bracket;
            return new
            {
                id = _compId,
                version = _version,
                phase = PhaseNames[_phase],
                judges = _judges.Select(j => new
                {
                    name = ClientOf(j.Guid)?.Name ?? j.Name,
                    sessionId = SessionOf(j.Guid),
                }).ToList(),
                entrants = ranked.Select((e, i) =>
                {
                    var client = ClientOf(e.Guid);
                    if (client?.Name is { Length: > 0 } name) e.Name = name;
                    return new
                    {
                        id = e.Id,
                        name = e.Name,
                        sessionId = client != null ? client.SessionId : -1,
                        q1 = e.Q1,
                        q2 = e.Q2,
                        best = e.Best,
                        rank = i + 1,
                        seed = e.Seed,
                        tied = (i > 0 && CompetitionLogic.Tied(ranked[i - 1], e)) ||
                               (i + 1 < ranked.Count && CompetitionLogic.Tied(e, ranked[i + 1])),
                        canMoveUp = i > 0 && CompetitionLogic.Tied(ranked[i - 1], e),
                    };
                }).ToList(),
                declined = _declined.Select(SessionOf).Where(s => s >= 0).ToList(),
                calledEntrant = _calledEntrant,
                calledBattle = _calledBattle,
                bracket = b == null ? null : new
                {
                    size = b.Size,
                    rounds = b.Rounds,
                    byes = b.Byes,
                    battles = b.Battles.Select(x => new
                    {
                        id = x.Id,
                        round = x.Round,
                        slot = x.Slot,
                        third = x.Third,
                        a = x.A,
                        b = x.B,
                        leader = CompetitionLogic.Leader(x, SeedOf),
                        winner = x.Winner,
                        bye = x.Bye,
                        omt = x.Omt,
                        ready = x.Ready,
                        blocked = CompetitionLogic.Blocked(b, x),
                    }).ToList(),
                    podium = b.Finished
                        ? new List<int> { b.Final.Winner, b.Final.Loser, b.ThirdPlace }
                        : new List<int>(),
                },
            };
        }
    }
}
