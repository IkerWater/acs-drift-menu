using AssettoServer.Network.ClientMessages;

namespace AcsDriftServerPlugin;

/// <summary>Cliente → servidor: solicita el estado de administrador de esta conexión.</summary>
[OnlineEvent(Key = "ACP_AdminStatusRequest")]
public class AdminStatusRequestPacket : OnlineEvent<AdminStatusRequestPacket>
{
    [OnlineEventField(Name = "request")]
    public byte Request;
}

/// <summary>Servidor → cliente: indica si esta conexión tiene permisos de administrador.</summary>
[OnlineEvent(Key = "ACP_AdminStatusResponse")]
public class AdminStatusResponsePacket : OnlineEvent<AdminStatusResponsePacket>
{
    [OnlineEventField(Name = "isAdmin")]
    public byte IsAdmin;
}

/// <summary>Cliente → servidor: solicita cambiar a un preset; el servidor valida que sea admin.</summary>
[OnlineEvent(Key = "ACP_AdminPresetChange")]
public class AdminPresetChangePacket : OnlineEvent<AdminPresetChangePacket>
{
    [OnlineEventField(Name = "presetId")]
    public ushort PresetId;
}

/// <summary>Cliente → servidor: acción de un administrador sobre un jugador. action: 1 advertir, 2 expulsar,
/// 3 banear. reason (solo al advertir): 1 bloquear pista, 2 comportamiento inadecuado, 3 texto libre en text.
/// target es el SessionId. El servidor valida que sea admin.</summary>
[OnlineEvent(Key = "ACP_AdminPlayerAction")]
public class AdminPlayerActionPacket : OnlineEvent<AdminPlayerActionPacket>
{
    [OnlineEventField(Name = "action")]
    public byte Action;

    [OnlineEventField(Name = "reason")]
    public byte Reason;

    [OnlineEventField(Name = "target")]
    public byte Target;

    [OnlineEventField(Name = "text", Size = AdminWarningPacket.TextSize)]
    public string Text = "";
}

/// <summary>Servidor → solo el piloto advertido: advertencia de un administrador (reason y text como en
/// ACP_AdminPlayerAction). Text no puede pasar de TextSize bytes en UTF-8: el envío lanzaría una excepción.</summary>
[OnlineEvent(Key = "ACP_AdminWarning")]
public class AdminWarningPacket : OnlineEvent<AdminWarningPacket>
{
    // Bytes. Tiene que coincidir con TEXT_SIZE en features/players.lua.
    public const int TextSize = 100;

    [OnlineEventField(Name = "reason")]
    public byte Reason;

    [OnlineEventField(Name = "text", Size = TextSize)]
    public string Text = "";
}

/// <summary>Cliente → servidor: acción del menú (1 = proponer, 2 = a favor, 3 = en contra).</summary>
[OnlineEvent(Key = "ACP_MapVoteAction")]
public class MapVoteActionPacket : OnlineEvent<MapVoteActionPacket>
{
    [OnlineEventField(Name = "action")]
    public byte Action;

    [OnlineEventField(Name = "id")]
    public ushort Id;
}

/// <summary>Servidor → clientes: el circuito va a cambiar; reconectar tras "time" segundos.</summary>
[OnlineEvent(Key = "ACP_MapVoteReconnect")]
public class MapVoteReconnectPacket : OnlineEvent<MapVoteReconnectPacket>
{
    [OnlineEventField(Name = "time")]
    public ushort Time;
}

/// <summary>Cliente → servidor: acción del fantasma (1 grabar, 2 parar (queda pendiente), 3 cancelar, 4 cargar id,
/// 5 quitar, 6 borrar id, 7 guardar la pendiente, 8 descartarla). Solo administradores.</summary>
[OnlineEvent(Key = "ACP_GhostAction")]
public class GhostActionPacket : OnlineEvent<GhostActionPacket>
{
    [OnlineEventField(Name = "action")]
    public byte Action;

    [OnlineEventField(Name = "id")]
    public ushort Id;
}

/// <summary>Servidor → quien pregunta: estado del fantasma (0 libre, 1 grabando, 2 guardada, 3 error,
/// 4 pendiente de confirmar).</summary>
[OnlineEvent(Key = "ACP_GhostState")]
public class GhostStatePacket : OnlineEvent<GhostStatePacket>
{
    [OnlineEventField(Name = "state")]
    public byte State;

    [OnlineEventField(Name = "seconds")]
    public ushort Seconds;

    [OnlineEventField(Name = "code")]
    public byte Code;

    [OnlineEventField(Name = "id")]
    public ushort Id;
}

/// <summary>Cliente → servidor: pedales y volante del piloto mientras graba un fantasma (los paquetes
/// de posición de AC no llevan freno, embrague ni freno de mano). Solo se aceptan del coche que graba.</summary>
[OnlineEvent(Key = "ACP_GhostPedals")]
public class GhostPedalsPacket : OnlineEvent<GhostPedalsPacket>
{
    [OnlineEventField(Name = "brake")]
    public byte Brake;

    [OnlineEventField(Name = "clutch")]
    public byte Clutch;

    [OnlineEventField(Name = "handbrake")]
    public byte Handbrake;

    // Grados del volante + 32768 (ushort: los paquetes servidor-cliente solo usan tipos sin signo ya probados).
    [OnlineEventField(Name = "steer")]
    public ushort Steer;
}

/// <summary>Servidor → clientes: telemetría del fantasma durante la reproducción, para la vista de
/// espectador. Solo se envía si la pasada se grabó con pedales (GhostMeta.HasPedals).</summary>
[OnlineEvent(Key = "ACP_GhostTelem")]
public class GhostTelemPacket : OnlineEvent<GhostTelemPacket>
{
    [OnlineEventField(Name = "slot")]
    public byte Slot;

    [OnlineEventField(Name = "gas")]
    public byte Gas;

    [OnlineEventField(Name = "brake")]
    public byte Brake;

    [OnlineEventField(Name = "clutch")]
    public byte Clutch;

    [OnlineEventField(Name = "handbrake")]
    public byte Handbrake;

    // Grados del volante + 32768, como en ACP_GhostPedals.
    [OnlineEventField(Name = "steer")]
    public ushort Steer;
}

/// <summary>Cliente → servidor: acción de la competición de drift (ver CompetitionService para la lista).
/// Campos en orden alfabético, igual que en el menú (features/competition.lua).</summary>
[OnlineEvent(Key = "ACP_CompAction")]
public class CompActionPacket : OnlineEvent<CompActionPacket>
{
    [OnlineEventField(Name = "action")]
    public byte Action;

    [OnlineEventField(Name = "extra")]
    public byte Extra;

    [OnlineEventField(Name = "target")]
    public byte Target;

    [OnlineEventField(Name = "value")]
    public ushort Value;
}

/// <summary>Servidor → clientes: aviso de la competición para mostrarlo en pantalla. Los nombres no viajan:
/// el menú los saca de GET /comp/state. a y b son ids de inscrito (0 = nadie).</summary>
[OnlineEvent(Key = "ACP_CompNotice")]
public class CompNoticePacket : OnlineEvent<CompNoticePacket>
{
    [OnlineEventField(Name = "a")]
    public byte A;

    [OnlineEventField(Name = "b")]
    public byte B;

    [OnlineEventField(Name = "kind")]
    public byte Kind;

    [OnlineEventField(Name = "value")]
    public ushort Value;
}
