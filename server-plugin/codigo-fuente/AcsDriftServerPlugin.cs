using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using AssettoServer;
using AssettoServer.Network.Tcp;
using AssettoServer.Server;
using AssettoServer.Server.Configuration;
using AssettoServer.Shared.Network.Packets.Outgoing;
using Microsoft.Extensions.Hosting;
using Serilog;

namespace AcsDriftServerPlugin;

/// <summary>
/// Servicios de servidor para el menú ClippingPoint: API de coches y presets, estado de administrador,
/// votación pública de circuito y acciones administrativas. Los cambios se aplican reiniciando
/// AssettoServer dentro del mismo proceso.
/// </summary>
public class AcsDriftServerPlugin : BackgroundService
{
    private sealed class VoteState
    {
        public required TrackEntry Entry { get; init; }
        public required string ProposerName { get; init; }
        public required int ConnectedAtStart { get; init; }
        public required int Needed { get; init; }
        public required DateTime EndsAt { get; init; }
        public Dictionary<byte, bool> Votes { get; } = new();
        public int Yes => Votes.Count(v => v.Value);
        public int No => Votes.Count(v => !v.Value);
    }

    private const string Tag = "[Map]";
    private const string PresetKickReasonText = "PRESET CHANGE: rejoin through Content Manager and choose a car";
    private const int PresetKickDisplaySeconds = 2;

    private readonly MapVoteConfiguration _config;
    private readonly ACServerConfiguration _serverConfig;
    private readonly EntryCarManager _entryCarManager;
    private readonly TrackCatalog _catalog;
    private readonly PresetCatalog _presetCatalog;
    private readonly CompetitionService _competition;

    private readonly object _lock = new();
    private VoteState? _vote;
    private TrackEntry? _pendingEntry;
    private PresetEntry? _pendingPreset;
    private DateTime _pendingAt;
    // Cambio que ya se está aplicando (_restarting): el menú sigue mostrando su nombre hasta el reinicio.
    private TrackEntry? _applyingEntry;
    private PresetEntry? _applyingPreset;
    private DateTime _nextAllowedStart = DateTime.MinValue;
    private bool _restarting;

    public AcsDriftServerPlugin(MapVoteConfiguration config,
        ACServerConfiguration serverConfig,
        EntryCarManager entryCarManager,
        TrackCatalog catalog,
        PresetCatalog presetCatalog,
        CompetitionService competition,
        CSPServerScriptProvider scriptProvider,
        CSPClientMessageTypeManager clientMessageTypeManager,
        CSPFeatureManager cspFeatureManager)
    {
        _config = config;
        _serverConfig = serverConfig;
        _entryCarManager = entryCarManager;
        _catalog = catalog;
        _presetCatalog = presetCatalog;
        _competition = competition;

        if (serverConfig.Extra.EnableClientMessages)
        {
            // Menú del juego y reconexión automática
            var luaPath = Path.Join(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location), "lua", "mapvote.lua");
            if (File.Exists(luaPath))
                scriptProvider.AddScript(File.ReadAllText(luaPath), "mapvote.lua");
            else
                Log.Warning("ClippingPoint Server: {Path} not found; only chat commands will be available", luaPath);

            clientMessageTypeManager.RegisterOnlineEvent<MapVoteActionPacket>(OnAction);
            clientMessageTypeManager.RegisterOnlineEvent<AdminStatusRequestPacket>(OnAdminStatusRequest);
            clientMessageTypeManager.RegisterOnlineEvent<AdminPresetChangePacket>(OnAdminPresetChange);
            clientMessageTypeManager.RegisterOnlineEvent<AdminPlayerActionPacket>(OnAdminPlayerAction);
            // VotingPresetPlugin también la declara y añadirla dos veces rompe el arranque:
            // si ese plugin está activado, se la dejamos a él.
            var votingPreset = serverConfig.Extra.EnablePlugins?.Any(p =>
                string.Equals(p, "VotingPresetPlugin", StringComparison.OrdinalIgnoreCase)) == true;
            if (!votingPreset)
            {
                try { cspFeatureManager.Add(new CSPFeature { Name = "FREQUENT_TRACK_CHANGES" }); }
                catch (ArgumentException) { Log.Debug("ClippingPoint Server: FREQUENT_TRACK_CHANGES already declared by another plugin"); }
            }
        }
        else
        {
            Log.Warning("ClippingPoint Server: EnableClientMessages is disabled in extra_cfg.yml: " +
                        "the menu and automatic reconnect will be unavailable; only chat commands will work");
        }
    }

    // ------------------------------------------------------------------ utilidades
    private static void Send(ACTcpClient client, string message) => client.SendChatMessage($"{Tag} {message}");
    private void Broadcast(string message) => _entryCarManager.BroadcastChat($"{Tag} {message}");

    private int ConnectedCount() => _entryCarManager.ConnectedCars.Count;

    /// <summary>Votación abierta o cambio de circuito/preset en marcha. Sin lock: lo consulta CompetitionService
    /// con el suyo tomado (el plugin solo lee CompetitionService.IsActive, también sin lock).</summary>
    internal bool ChangePending => _vote != null || _pendingEntry != null || _pendingPreset != null || _restarting;

    // Un reinicio borraría la competición (vive en memoria): no se cambia de circuito ni de preset mientras dure.
    private bool BlockedByCompetition(ACTcpClient client)
    {
        if (!_competition.IsActive) return false;
        Send(client, "A drift competition is running: finish or cancel it first.");
        return true;
    }

    private (string Track, string Layout) CurrentTrack => TrackOf(_serverConfig);

    // Circuito y layout actuales del servidor. Lo usan también los fantasmas (GhostService).
    internal static (string Track, string Layout) TrackOf(ACServerConfiguration serverConfig)
    {
        // El circuito puede llevar el prefijo de versión mínima de CSP: "csp/2651/../mi_circuito"
        var track = serverConfig.Server.Track ?? "";
        var idx = track.LastIndexOf("../", StringComparison.Ordinal);
        if (idx >= 0) track = track[(idx + 3)..];
        return (track, serverConfig.Server.TrackConfig ?? "");
    }

    private string CurrentName()
    {
        var (track, layout) = CurrentTrack;
        return _catalog.Find(track, layout)?.Name ?? (layout.Length > 0 ? $"{track} [{layout}]" : track);
    }

    private static int Remaining(DateTime until) => Math.Max(0, (int)Math.Ceiling((until - DateTime.UtcNow).TotalSeconds));

    // ------------------------------------------------------------------ menú (online event)
    private void OnAction(ACTcpClient client, MapVoteActionPacket packet)
    {
        switch (packet.Action)
        {
            case 1: StartVote(client, packet.Id); break;
            case 2: CastVote(client, true); break;
            case 3: CastVote(client, false); break;
        }
    }

    // ACTcpClient.IsAdministrator (comprobado en 0.0.55-pre45) es lo que mira [RequireAdmin], p.ej. /mapset.
    // Solo sirve para que el menú muestre u oculte opciones: los comandos de admin lo siguen comprobando.
    // Se responde solo a quien pregunta, nunca por broadcast.
    private static void OnAdminStatusRequest(ACTcpClient client, AdminStatusRequestPacket packet)
    {
        client.SendPacket(new AdminStatusResponsePacket
        {
            IsAdmin = client.IsAdministrator ? (byte)1 : (byte)0
        });
    }

    private void OnAdminPresetChange(ACTcpClient client, AdminPresetChangePacket packet)
    {
        if (!client.IsAdministrator)
        {
            Send(client, "This action requires administrator privileges.");
            return;
        }

        AdminSetPreset(client, packet.PresetId);
    }

    // ------------------------------------------------------------------ gestión de jugadores (admin)
    private const byte WarnReasonBlocking = 1;
    private const byte WarnReasonBehaviour = 2;
    private const byte WarnReasonCustom = 3;

    private void OnAdminPlayerAction(ACTcpClient client, AdminPlayerActionPacket packet)
        => _ = HandlePlayerActionAsync(client, packet);

    // Nadie espera esta tarea: cualquier error tiene que quedar en el log aquí.
    private async Task HandlePlayerActionAsync(ACTcpClient client, AdminPlayerActionPacket packet)
    {
        try
        {
            if (!client.IsAdministrator)
            {
                Send(client, "This action requires administrator privileges.");
                return;
            }

            var target = _entryCarManager.ConnectedCars.Values
                .Select(car => car.Client)
                .OfType<ACTcpClient>()
                .FirstOrDefault(c => c.SessionId == packet.Target);
            if (target == null) { Send(client, "That player is no longer connected."); return; }
            if (target == client) { Send(client, "You cannot do that to yourself."); return; }

            switch (packet.Action)
            {
                case 1:
                    Warn(client, target, packet);
                    break;
                // Mismas reglas que /kick y /ban de AssettoServer. KickAsync y BanAsync lo anuncian en el chat.
                case 2:
                    if (target.IsAdministrator) { Send(client, "You cannot kick an administrator."); return; }
                    Log.Information("ClippingPoint Server: {Admin} kicks {Name} ({Guid})", client.Name, target.Name, target.Guid);
                    await _entryCarManager.KickAsync(target, (string?)null, client);
                    break;
                case 3:
                    if (target.IsAdministrator) { Send(client, "You cannot ban an administrator."); return; }
                    Log.Information("ClippingPoint Server: {Admin} bans {Name} ({Guid})", client.Name, target.Name, target.Guid);
                    await _entryCarManager.BanAsync(target, null, client);
                    break;
            }
        }
        catch (Exception ex)
        {
            Log.Error(ex, "ClippingPoint Server: admin action {Action} by {Name} failed", packet.Action, client.Name);
        }
    }

    // La advertencia solo la recibe el piloto advertido: nunca por broadcast ni por chat.
    private static void Warn(ACTcpClient client, ACTcpClient target, AdminPlayerActionPacket packet)
    {
        if (packet.Reason is < WarnReasonBlocking or > WarnReasonCustom) { Send(client, "Invalid warning."); return; }
        var text = packet.Reason == WarnReasonCustom ? CleanWarningText(packet.Text) : "";
        if (packet.Reason == WarnReasonCustom && text.Length == 0) { Send(client, "The warning is empty."); return; }

        target.SendPacket(new AdminWarningPacket { Reason = packet.Reason, Text = text });
        Send(client, $"Warning sent to {target.Name}.");
        Log.Information("ClippingPoint Server: {Admin} warns {Name} ({Guid}), reason {Reason} {Text}",
            client.Name, target.Name, target.Guid, packet.Reason, text);
    }

    // Una línea sin caracteres de control y de AdminWarningPacket.TextSize bytes como mucho, sin partir un carácter.
    private static string CleanWarningText(string? text)
    {
        text ??= "";
        var end = text.IndexOf('\0');
        if (end >= 0) text = text[..end];

        var clean = new StringBuilder();
        var bytes = 0;
        foreach (var rune in text.Trim().EnumerateRunes())
        {
            var r = Rune.IsControl(rune) ? new Rune(' ') : rune;
            bytes += r.Utf8SequenceLength;
            if (bytes > AdminWarningPacket.TextSize) break;
            clean.Append(r.ToString());
        }
        return clean.ToString().Trim();
    }

    // ------------------------------------------------------------------ acciones de jugador
    internal void StartVote(ACTcpClient client, int id)
    {
        lock (_lock)
        {
            if (_pendingEntry != null || _pendingPreset != null || _restarting) { Send(client, "A track or preset change is already in progress."); return; }
            if (_vote != null) { Send(client, "A vote is already in progress. Vote with /mapyes or /mapno."); return; }
            if (BlockedByCompetition(client)) return;

            var now = DateTime.UtcNow;
            if (now < _nextAllowedStart) { Send(client, $"Wait {Remaining(_nextAllowedStart)} s before proposing another track."); return; }
            if (!_catalog.TryGet(id, out var entry)) { Send(client, "Invalid number. Check the list with /maplist."); return; }

            var (curTrack, curLayout) = CurrentTrack;
            if (string.Equals(entry.Track, curTrack, StringComparison.OrdinalIgnoreCase) &&
                string.Equals(entry.Layout, curLayout, StringComparison.OrdinalIgnoreCase))
            {
                Send(client, "You are already on that track.");
                return;
            }

            var connected = Math.Max(1, ConnectedCount());
            _vote = new VoteState
            {
                Entry = entry,
                ProposerName = client.Name ?? "?",
                ConnectedAtStart = connected,
                Needed = connected / 2 + 1, // estrictamente más del 50 %
                EndsAt = now.AddSeconds(_config.VoteDurationSeconds)
            };
            _nextAllowedStart = now.AddSeconds(_config.CooldownSeconds);

            Broadcast($"{_vote.ProposerName} proposes: {entry.Name}. {_vote.Needed} of {connected} votes in favor are required. " +
                      $"Vote in the ClippingPoint menu or use /mapyes and /mapno ({_config.VoteDurationSeconds} s).");

            if (_config.ProposerVotesYes)
                RegisterVote(client, true);
        }
    }

    internal void CastVote(ACTcpClient client, bool yes)
    {
        lock (_lock)
        {
            if (_vote == null) { Send(client, "There is no vote in progress."); return; }
            RegisterVote(client, yes);
        }
    }

    // con _lock tomado
    private void RegisterVote(ACTcpClient client, bool yes)
    {
        var vote = _vote!;
        vote.Votes[client.SessionId] = yes;
        Send(client, yes ? $"Vote in favor recorded ({vote.Yes}/{vote.Needed})." : $"Vote against recorded ({vote.Yes}/{vote.Needed} in favor).");
        if (vote.Yes >= vote.Needed)
            Approve($"Aprobado ({vote.Yes}/{vote.Needed})");
        else if (vote.No > vote.ConnectedAtStart - vote.Needed)
        {
            // ya no puede salir: cerrarla antes de tiempo
            Broadcast($"Vote rejected: {vote.No} against. Staying on {CurrentName()}.");
            _vote = null;
        }
    }

    // con _lock tomado
    private void Approve(string why)
    {
        var entry = _vote?.Entry ?? _pendingEntry!;
        _vote = null;
        _pendingEntry = entry;
        _pendingAt = DateTime.UtcNow.AddSeconds(_config.ChangeDelaySeconds);
        Broadcast($"{why}: {entry.Name}. Track changes in {_config.ChangeDelaySeconds + _config.TransitionSeconds} s.");
        Log.Information("ClippingPoint Server: approved {Name} ({Track}/{Layout})", entry.Name, entry.Track, entry.Layout);
    }

    internal void AdminSet(ACTcpClient client, int id)
    {
        lock (_lock)
        {
            if (_restarting || _pendingEntry != null || _pendingPreset != null) { Send(client, "A track or preset change is already in progress."); return; }
            if (BlockedByCompetition(client)) return;
            if (!_catalog.TryGet(id, out var entry)) { Send(client, "Invalid number. Check the list with /maplist."); return; }
            _vote = null;
            _pendingEntry = entry;
            Approve("Change forced by an administrator");
        }
    }

    internal void AdminSetPreset(ACTcpClient client, int id)
    {
        lock (_lock)
        {
            if (!client.IsAdministrator)
            {
                Send(client, "This action requires administrator privileges.");
                return;
            }
            if (_restarting || _pendingEntry != null || _pendingPreset != null)
            {
                Send(client, "A change is already in progress.");
                return;
            }
            if (BlockedByCompetition(client)) return;
            if (!_presetCatalog.TryGet(id, out var preset))
            {
                Send(client, "Invalid preset. Reload the menu and try again.");
                return;
            }
            if (preset.IsCurrent)
            {
                Send(client, "That preset is already active.");
                return;
            }

            _vote = null;
            _pendingPreset = preset;
            _pendingAt = DateTime.UtcNow.AddSeconds(_config.ChangeDelaySeconds);
            var totalSeconds = _config.ChangeDelaySeconds + _config.TransitionSeconds + PresetKickDisplaySeconds;
            Broadcast($"An administrator is switching to preset {preset.Name}. The server will restart in {totalSeconds} s.");
            Log.Information("ClippingPoint Server: preset change to {Name} scheduled", preset.Name);
        }
    }

#if MAPVOTE_TEST
    internal string TestPreset(int id)
    {
        lock (_lock)
        {
            if (!_presetCatalog.TryGet(id, out var preset)) return "invalid id";
            _pendingPreset = preset;
            _pendingAt = DateTime.UtcNow.AddSeconds(_config.ChangeDelaySeconds);
            return "ok: " + preset.Name;
        }
    }

    internal string TestApply(int id)
    {
        lock (_lock)
        {
            if (!_catalog.TryGet(id, out var entry)) return "invalid id";
            _pendingEntry = entry;
            Approve("TEST");
            return "ok: " + entry.Name;
        }
    }
#endif

    internal void Cancel(ACTcpClient client)
    {
        lock (_lock)
        {
            if (_restarting) { Send(client, "Too late: the server is already restarting."); return; }
            if (_vote == null && _pendingEntry == null && _pendingPreset == null) { Send(client, "There is nothing to cancel."); return; }
            _vote = null;
            _pendingEntry = null;
            _pendingPreset = null;
            Broadcast("Vote or change cancelled by an administrator.");
        }
    }

    internal void SendList(ACTcpClient client, int page)
    {
        const int perPage = 8;
        var entries = _catalog.Entries;
        if (entries.Count == 0) { Send(client, "No tracks are installed on the server."); return; }
        var pages = Math.Max(1, (int)Math.Ceiling(entries.Count / (double)perPage));
        page = Math.Clamp(page, 1, pages);
        Send(client, $"Tracks {page}/{pages} (propose one with /mapstart <number>):");
        foreach (var e in entries.Skip((page - 1) * perPage).Take(perPage))
            client.SendChatMessage($"  {e.Id} - {e.Name}");
        if (page < pages) client.SendChatMessage($"  More: /maplist {page + 1}");
    }

    internal void SendStatus(ACTcpClient client)
    {
        lock (_lock)
        {
            Send(client, $"Current track: {CurrentName()}");
            if (_pendingEntry != null)
                Send(client, $"Changing to {_pendingEntry.Name} in {Remaining(_pendingAt) + _config.TransitionSeconds} s.");
            else if (_vote != null)
                Send(client, $"Vote: {_vote.Entry.Name} · {_vote.Yes}/{_vote.Needed} in favor · {Remaining(_vote.EndsAt)} s.");
            else if (DateTime.UtcNow < _nextAllowedStart)
                Send(client, $"Another vote can be started in {Remaining(_nextAllowedStart)} s.");
        }
    }

    internal void Reload(ACTcpClient client)
    {
        _catalog.Reload();
        Send(client, $"Track list reloaded: {_catalog.Entries.Count} tracks.");
    }

    // ------------------------------------------------------------------ estado para el menú (HTTP)
    internal object GetStatus()
    {
        lock (_lock)
        {
            var (track, layout) = CurrentTrack;
            var v = _vote;
            var entry = _pendingEntry ?? _applyingEntry;
            var preset = _pendingPreset ?? _applyingPreset;
            return new
            {
                current = new { track, layout, name = CurrentName() },
                active = v != null,
                proposal = v == null ? null : new { id = v.Entry.Id, name = v.Entry.Name },
                proposer = v?.ProposerName,
                yes = v?.Yes ?? 0,
                no = v?.No ?? 0,
                needed = v?.Needed ?? 0,
                connectedAtStart = v?.ConnectedAtStart ?? 0,
                secondsLeft = v == null ? 0 : Remaining(v.EndsAt),
                cooldownLeft = Remaining(_nextAllowedStart),
                changing = _pendingEntry != null || _pendingPreset != null || _restarting,
                changeKind = entry != null ? "track" : preset != null ? "preset" : null,
                changingTo = entry?.Name ?? preset?.Name,
                changeInSeconds = entry == null && preset == null
                    ? 0
                    : Remaining(_pendingAt) + _config.TransitionSeconds +
                      (preset == null ? 0 : PresetKickDisplaySeconds),
                voteDurationSeconds = _config.VoteDurationSeconds
            };
        }
    }

    // ------------------------------------------------------------------ bucle de control
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            TrackEntry? toApply = null;
            PresetEntry? presetToApply = null;
            try
            {
                lock (_lock)
                {
                    var now = DateTime.UtcNow;
                    if (_vote != null && now >= _vote.EndsAt)
                    {
                        Broadcast($"Vote rejected: {_vote.Yes}/{_vote.Needed} votes in favor. Staying on {CurrentName()}.");
                        _vote = null;
                    }

                    if (_pendingEntry != null && now >= _pendingAt && !_restarting)
                    {
                        toApply = _pendingEntry;
                        _applyingEntry = toApply;
                        _pendingEntry = null;
                        _restarting = true;
                    }
                    else if (_pendingPreset != null && now >= _pendingAt && !_restarting)
                    {
                        presetToApply = _pendingPreset;
                        _applyingPreset = presetToApply;
                        _pendingPreset = null;
                        _restarting = true;
                    }
                }

                if (toApply != null)
                    await ApplyChangeAsync(toApply, stoppingToken);
                else if (presetToApply != null)
                    await ApplyPresetChangeAsync(presetToApply, stoppingToken);
            }
            catch (OperationCanceledException) { break; }
            catch (Exception ex)
            {
                Log.Error(ex, "ClippingPoint Server: error in control loop");
                lock (_lock)
                {
                    _restarting = false;
                    _applyingEntry = null;
                    _applyingPreset = null;
                }
            }

            try { await Task.Delay(500, stoppingToken); }
            catch (OperationCanceledException) { break; }
        }
    }

    // ------------------------------------------------------------------ cambio de circuito
    private static readonly Regex TrackLine = new(@"^\s*TRACK\s*=.*$", RegexOptions.Multiline | RegexOptions.IgnoreCase);
    private static readonly Regex LayoutLine = new(@"^\s*CONFIG_TRACK\s*=.*$", RegexOptions.Multiline | RegexOptions.IgnoreCase);
    private static readonly Regex ServerSection = new(@"^\s*\[SERVER\]\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase);

    private static void WriteTrack(string serverCfgPath, string track, string layout)
    {
        var text = File.ReadAllText(serverCfgPath);
        text = TrackLine.IsMatch(text) ? TrackLine.Replace(text, $"TRACK={track}", 1) : InsertInServer(text, $"TRACK={track}");
        text = LayoutLine.IsMatch(text) ? LayoutLine.Replace(text, $"CONFIG_TRACK={layout}", 1) : InsertInServer(text, $"CONFIG_TRACK={layout}");
        var tmp = serverCfgPath + ".tmp";
        File.WriteAllText(tmp, text);
        File.Move(tmp, serverCfgPath, true);
    }

    private static string InsertInServer(string text, string line)
    {
        var m = ServerSection.Match(text);
        return m.Success ? text.Insert(m.Index + m.Length, "\n" + line) : $"[SERVER]\n{line}\n" + text;
    }

    private async Task ApplyChangeAsync(TrackEntry entry, CancellationToken token)
    {
        // Se escribe el nombre de carpeta tal cual: AssettoServer añade él mismo el prefijo "csp/<versión>/../"
        var newTrack = entry.Track;

        // Nunca se modifica un preset: el cambio va a la configuración de arranque (cfg/).
        // Si ahora mismo está en pista un preset (lo cargó la votación entre presets), se copia
        // su server_cfg.ini a cfg/ para conservar su clima y reglas, y se reinicia desde cfg/.
        var startupCfg = Path.GetFullPath(Path.Join("cfg", "server_cfg.ini"));
        var runningCfg = Path.GetFullPath(Path.Join(_serverConfig.BaseFolder, "server_cfg.ini"));
        var fromPreset = !string.Equals(startupCfg, runningCfg, StringComparison.Ordinal);
        if (fromPreset && File.Exists(runningCfg))
        {
            File.Copy(runningCfg, startupCfg + ".tmp", true);
            File.Move(startupCfg + ".tmp", startupCfg, true);
            // y sus coches: cada preset puede tener los suyos
            var runningEntry = Path.Join(_serverConfig.BaseFolder, "entry_list.ini");
            var startupEntry = Path.Join("cfg", "entry_list.ini");
            if (File.Exists(runningEntry))
            {
                File.Copy(runningEntry, startupEntry + ".tmp", true);
                File.Move(startupEntry + ".tmp", startupEntry, true);
            }
            Log.Information("ClippingPoint Server: copied {From} to cfg/ (the preset is not modified)", _serverConfig.BaseFolder);
        }

        var targets = new List<string> { startupCfg };
        if (_config.ApplyToAllPresets)
        {
            targets.Add(Path.Join("cfg", "server_cfg.ini"));
            if (Directory.Exists("presets"))
                targets.AddRange(Directory.GetDirectories("presets").Select(d => Path.Join(d, "server_cfg.ini")));
        }

        foreach (var path in targets.Select(Path.GetFullPath).Distinct().Where(File.Exists))
        {
            WriteTrack(path, newTrack, entry.Layout);
            Log.Information("ClippingPoint Server: {Path} -> {Track} / '{Layout}'", path, newTrack, entry.Layout);
        }

        await NotifyAndRestartAsync(entry.Name, fromPreset ? null : _serverConfig.Preset, token);
    }

    private async Task ApplyPresetChangeAsync(PresetEntry preset, CancellationToken token)
    {
        Broadcast($"Switching to preset {preset.Name}: the server will restart in " +
                  $"{_config.TransitionSeconds + PresetKickDisplaySeconds} s. " +
                  "Wait in Content Manager, then rejoin and choose a car from the new list.");
        await Task.Delay(_config.TransitionSeconds * 1000, token);

        var clients = _entryCarManager.ConnectedCars.Values
            .Select(car => car.Client)
            .OfType<ACTcpClient>()
            .ToArray();
        // Cada jugador por separado y sin dejar que uno que ya se ha ido corte el bucle:
        // una excepción aquí cancelaría el reinicio y el servidor se quedaría con el preset viejo.
        foreach (var client in clients)
        {
            try
            {
                client.SendPacket(new CSPKickBanMessageOverride { Message = PresetKickReasonText });
                client.SendPacket(new KickCar { SessionId = client.SessionId, Reason = KickReason.Kicked });
            }
            catch (Exception ex) { Log.Debug(ex, "ClippingPoint Server: could not notify {Name}", client.Name); }
        }

        await Task.Delay(TimeSpan.FromSeconds(PresetKickDisplaySeconds), token);
        foreach (var client in clients)
        {
            // ACTcpClient.DisconnectAsync no es público en pre45: KickAsync es la vía pública que cierra la conexión
            try { await _entryCarManager.KickAsync(client, KickReason.Kicked, "preset change", PresetKickReasonText); }
            catch (Exception ex) { Log.Debug(ex, "ClippingPoint Server: could not disconnect {Name}", client.Name); }
        }

        await RestartAsync(preset.Name, preset.Folder, 0, token);
    }

    private async Task NotifyAndRestartAsync(string name, string? preset, CancellationToken token)
    {
        if (_serverConfig.Extra.EnableClientMessages && _config.EnableReconnect)
        {
            Broadcast($"Loading {name}: you will be reconnected in {_config.TransitionSeconds} s.");
            _entryCarManager.BroadcastPacket(new MapVoteReconnectPacket { Time = (ushort)_config.TransitionSeconds });
        }
        else
        {
            // Do not broadcast KickCar with SessionId 255: it can crash the client.
            // Players disconnect when the server restarts.
            Broadcast($"Loading {name}: the server is restarting. Please rejoin in a few seconds.");
        }

        await RestartAsync(name, preset, Math.Max(1, _config.TransitionSeconds - 1), token);
    }

    private async Task RestartAsync(string name, string? preset, int delaySeconds, CancellationToken token)
    {
        await Task.Delay(delaySeconds * 1000, token);
        Log.Information("ClippingPoint Server: restarting server with {Name}", name);
        Program.RestartServer(
            preset,
            portOverrides: new PortOverrides
            {
                TcpPort = _serverConfig.Server.TcpPort,
                UdpPort = _serverConfig.Server.UdpPort,
                HttpPort = _serverConfig.Server.HttpPort
            });
    }
}
