namespace AcsDriftServerPlugin;

// Lógica pura de la competición de drift: ranking de la clasificación, sembrado del cuadro, byes y
// avance de rondas. No depende de AssettoServer (se puede probar aparte). La usa CompetitionService.
//
// Convenciones (las mismas que ve el menú en /comp/state, que no admite null dentro de listas):
// - Los inscritos se numeran desde 1. 0 = "nadie / por decidir".
// - Las puntuaciones van ×10 (0..1000 = 0,0..100,0). -1 = sin puntuar.

internal sealed class CompEntrant
{
    public required byte Id { get; init; }
    public required ulong Guid { get; init; }
    public required string Name { get; set; }
    public int Q1 { get; set; } = -1;
    public int Q2 { get; set; } = -1;
    // Desempate manual del juez: menor = mejor. Empieza igual que el Id (orden de inscripción).
    public int TieOrder { get; set; }
    // Posición con la que entra en el cuadro (1 = mejor). 0 = no entra.
    public int Seed { get; set; }

    public bool Complete => Q1 >= 0 && Q2 >= 0;
    public int Best => Math.Max(Q1, Q2);
    public int Second => Math.Min(Q1, Q2);
}

internal sealed class CompBattle
{
    public required byte Id { get; init; }
    public required int Round { get; init; }   // 0 = primera ronda; Rounds - 1 = final
    public required int Slot { get; init; }    // posición dentro de la ronda, de arriba abajo
    public bool Third { get; init; }           // batalla por el 3.er puesto
    public byte A { get; set; }
    public byte B { get; set; }
    public byte Winner { get; set; }
    public bool Bye { get; set; }              // A pasa sin rival
    public int Omt { get; set; }               // veces que el juez ha pedido One More Time

    public bool Ready => A != 0 && B != 0 && Winner == 0 && !Bye;
    public byte Loser => Winner == 0 || Bye ? (byte)0 : Winner == A ? B : A;
}

internal sealed class CompBracket
{
    public required int Size { get; init; }
    public required int Rounds { get; init; }
    public required bool Byes { get; init; }
    public List<CompBattle> Battles { get; } = new();
    public CompBattle? Third { get; set; }
    // 3.er puesto sin batalla: una semifinal fue un bye y solo hay un perdedor de semifinales.
    public byte ThirdDirect { get; set; }

    public CompBattle Final => Battles.First(b => b.Round == Rounds - 1 && !b.Third);
    public CompBattle? At(int round, int slot) => Battles.FirstOrDefault(b => !b.Third && b.Round == round && b.Slot == slot);
    public bool Finished => Final.Winner != 0 && (Third == null || Third.Winner != 0);
    public byte ThirdPlace => Third?.Winner ?? ThirdDirect;
}

internal static class CompetitionLogic
{
    public const int MinEntrants = 2;
    public const int MaxBracket = 32;

    // ------------------------------------------------------------------ clasificación
    // Mejor pasada, después la segunda y por último el desempate del juez.
    public static int Compare(CompEntrant a, CompEntrant b)
    {
        var c = b.Best.CompareTo(a.Best);
        if (c != 0) return c;
        c = b.Second.CompareTo(a.Second);
        if (c != 0) return c;
        c = a.TieOrder.CompareTo(b.TieOrder);
        return c != 0 ? c : a.Id.CompareTo(b.Id);
    }

    public static List<CompEntrant> Rank(IEnumerable<CompEntrant> entrants)
    {
        var list = entrants.ToList();
        list.Sort(Compare);
        return list;
    }

    // Empate que tiene que resolver el juez: mismas dos pasadas, y las dos puntuadas.
    public static bool Tied(CompEntrant a, CompEntrant b)
        => a.Complete && b.Complete && a.Best == b.Best && a.Second == b.Second;

    // El juez sube a un piloto por encima del que tiene justo delante, solo si están empatados.
    public static bool MoveUp(List<CompEntrant> ranked, CompEntrant who)
    {
        var i = ranked.IndexOf(who);
        if (i <= 0 || !Tied(ranked[i - 1], who)) return false;
        var above = ranked[i - 1];
        (above.TieOrder, who.TieOrder) = (who.TieOrder, above.TieOrder);
        if (above.TieOrder == who.TieOrder) above.TieOrder++; // no debería pasar, pero que no se quede igual
        return true;
    }

    // ------------------------------------------------------------------ cuadro
    public static int NextPow2(int n)
    {
        var p = 1;
        while (p < n) p <<= 1;
        return p;
    }

    // Orden de los seeds de arriba abajo en la primera ronda. Las parejas son consecutivas:
    // 8 -> [1,8,4,5,2,7,3,6] (1v8 arriba, 2v7 en la otra mitad, para que 1 y 2 solo se crucen en la final).
    public static int[] SeedOrder(int size)
    {
        var order = new List<int> { 1, 2 };
        if (size <= 1) return new[] { 1 };
        while (order.Count < size)
        {
            var sum = order.Count * 2 + 1;
            order = order.SelectMany(s => new[] { s, sum - s }).ToList();
        }
        return order.ToArray();
    }

    // Top N: N potencia de 2 entre 2 y 32, y no más que los inscritos (el resto queda fuera).
    // Byes: el tamaño es la siguiente potencia de 2 (los mejores pasan directos la primera ronda).
    public static string? ValidateSize(int size, int entrants, bool byes)
    {
        if (entrants < MinEntrants) return "At least 2 drivers are needed.";
        if (byes)
        {
            var needed = NextPow2(entrants);
            if (needed > MaxBracket) return "Too many drivers for a 32 bracket: use Top N.";
            return size == needed ? null : $"With byes the bracket must be {needed}.";
        }
        if (size < 2 || size > MaxBracket || (size & (size - 1)) != 0) return "Invalid bracket size.";
        return size <= entrants ? null : "Not enough drivers for that bracket.";
    }

    // ranked: la clasificación ya ordenada. Asigna Seed a cada inscrito (0 a los que no entran).
    public static CompBracket Build(IReadOnlyList<CompEntrant> ranked, int size, bool byes)
    {
        foreach (var e in ranked) e.Seed = 0;
        var playing = Math.Min(size, ranked.Count);
        for (var i = 0; i < playing; i++) ranked[i].Seed = i + 1;

        var rounds = 0;
        while ((1 << rounds) < size) rounds++;
        var bracket = new CompBracket { Size = size, Rounds = rounds, Byes = byes };

        byte nextId = 1;
        for (var r = 0; r < rounds; r++)
        {
            var count = size >> (r + 1);
            for (var s = 0; s < count; s++)
                bracket.Battles.Add(new CompBattle { Id = nextId++, Round = r, Slot = s });
        }

        var order = SeedOrder(size);
        for (var s = 0; s < size / 2; s++)
        {
            var battle = bracket.At(0, s)!;
            int seedA = order[s * 2], seedB = order[s * 2 + 1];
            battle.A = seedA <= playing ? ranked[seedA - 1].Id : (byte)0;
            battle.B = seedB <= playing ? ranked[seedB - 1].Id : (byte)0;
            // En el orden de SeedOrder el seed alto siempre va primero, así que el bye siempre es B.
            if (battle.B == 0 && battle.A != 0)
            {
                battle.Bye = true;
                battle.Winner = battle.A;
            }
        }
        // Los byes avanzan ya: el juez nunca tiene que pulsarlos.
        foreach (var battle in bracket.Battles.Where(b => b.Bye).ToList())
            Advance(bracket, battle);
        return bracket;
    }

    // Quién lidera la primera pasada: el mejor clasificado (menor seed).
    public static byte Leader(CompBattle battle, Func<byte, int> seedOf)
    {
        if (battle.A == 0 || battle.B == 0) return battle.A != 0 ? battle.A : battle.B;
        return seedOf(battle.A) <= seedOf(battle.B) ? battle.A : battle.B;
    }

    // La final no se puede llamar ni decidir mientras quede pendiente la batalla por el 3.º (va antes).
    public static bool Blocked(CompBracket bracket, CompBattle battle)
        => !battle.Third && battle.Round == bracket.Rounds - 1 && bracket.Third is { Winner: 0 };

    // Devuelve el error para el juez, o null si se ha aplicado.
    public static string? Decide(CompBracket bracket, CompBattle battle, byte winner)
    {
        if (!battle.Ready) return "That battle is not ready.";
        if (winner != battle.A && winner != battle.B) return "The winner must be one of the two drivers.";
        if (Blocked(bracket, battle)) return "Decide the battle for 3rd place before the final.";
        battle.Winner = winner;
        Advance(bracket, battle);
        return null;
    }

    private static void Advance(CompBracket bracket, CompBattle battle)
    {
        if (battle.Third || battle.Round >= bracket.Rounds - 1) return;
        var next = bracket.At(battle.Round + 1, battle.Slot / 2)!;
        if (battle.Slot % 2 == 0) next.A = battle.Winner; else next.B = battle.Winner;

        // Semifinales resueltas: batalla por el 3.º con los dos perdedores, o 3.º directo si una fue un bye.
        if (battle.Round != bracket.Rounds - 2) return;
        var semis = bracket.Battles.Where(b => !b.Third && b.Round == battle.Round).ToList();
        if (semis.Any(b => b.Winner == 0) || bracket.Third != null || bracket.ThirdDirect != 0) return;
        var losers = semis.Select(b => b.Loser).Where(id => id != 0).ToList();
        if (losers.Count == 2)
        {
            var third = new CompBattle
            {
                Id = (byte)(bracket.Battles.Max(b => b.Id) + 1),
                Round = bracket.Rounds - 1,
                Slot = 1,
                Third = true,
                A = losers[0],
                B = losers[1]
            };
            bracket.Battles.Add(third);
            bracket.Third = third;
        }
        else if (losers.Count == 1)
        {
            bracket.ThirdDirect = losers[0];
        }
    }
}
