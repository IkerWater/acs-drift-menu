using Microsoft.AspNetCore.Mvc;

namespace AcsDriftServerPlugin;

/// <summary>API HTTP de la competición para el menú del juego (solo lectura; las acciones van por evento online).</summary>
[ApiController]
[Route("comp")]
public class CompetitionController : ControllerBase
{
    private readonly CompetitionService _competition;

    public CompetitionController(CompetitionService competition)
    {
        _competition = competition;
    }

    [HttpGet("state")]
    public IActionResult State() => Ok(_competition.GetState());
}
