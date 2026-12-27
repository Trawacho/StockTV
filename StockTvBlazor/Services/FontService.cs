namespace StockTvBlazor.Services;

/// <summary>
/// Die waehlbaren Schriften. Sie werden mit der App ausgeliefert (wwwroot/fonts,
/// css/StockTV_Fonts.css): Die Seite rendert der Browser, nicht das Geraet, auf dem StockTV laeuft -
/// eine dort installierte Schrift kann auf dem Tablet fehlen, dann passen die Texte nicht mehr.
/// </summary>
public class FontService
{
	public const string DefaultFont = "Roboto";

	private static readonly string[] _fonts =
	[
		DefaultFont,
		"Roboto Condensed",
		"Barlow Semi Condensed",
		"Atkinson Hyperlegible Next",
		"Saira Semi Condensed"
	];

	public IReadOnlyList<string> GetAvailableFonts() => _fonts;

	/// <summary>Die anzuwendende Schrift: die gespeicherte, wenn sie mitgeliefert ist, sonst der Standard.</summary>
	public static string Resolve(string? stored) =>
		_fonts.Contains(stored) ? stored! : DefaultFont;
}
