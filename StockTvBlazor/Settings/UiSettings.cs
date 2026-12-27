using System.Text.Json.Serialization;

namespace StockTvBlazor.Settings;

public class UiSettings
{
	// Bleibt für ColorSettingsFactory (Hell/Dunkel-Logik)
	public enum Theme
	{
		Hell,
		Dunkel
	}

	public enum Richtung
	{
		Links,
		Rechts
	}

	public Richtung CurrentRichtung { get; set; } = Richtung.Links;
	public int MidColumnWidth { get; set; } = 90;
	public TableLayoutSettings TableLayout { get; set; } = new();
	public CellFontWeightSettings CellFontWeight { get; set; } = new();
	public string FontFamily { get; set; } = "";
	public AnspielFrameSettings AnspielFrame { get; set; } = new();

	public Guid? ActiveThemeId { get; set; }
	public List<CustomTheme> CustomThemes { get; set; } = new();

	// Stabile IDs für Built-in Themes
	public static readonly Guid HellThemeId = new("00000000-0000-0000-0000-000000000001");
	public static readonly Guid DunkelThemeId = new("00000000-0000-0000-0000-000000000002");

	private static readonly List<BuiltInTheme> _builtInThemes =
	[
		new BuiltInTheme { Id = HellThemeId,   Name = "Hell",   ThemeType = Theme.Hell },
		new BuiltInTheme { Id = DunkelThemeId, Name = "Dunkel", ThemeType = Theme.Dunkel }
	];

	/// <summary>
	/// Alle verfügbaren Themes: Built-in + Custom – einheitlich als ITheme-Liste.
	/// </summary>
	[JsonIgnore]
	public IReadOnlyList<ITheme> AllThemes =>
	[
		.. _builtInThemes,
		.. CustomThemes
	];

	/// <summary>
	/// Das aktuell aktive Theme. Fallback: Hell (ggf. das eigene Hell-Theme).
	/// </summary>
	[JsonIgnore]
	public ITheme ActiveTheme =>
		AllThemes.FirstOrDefault(t => t.Id == ActiveThemeId)
		?? ThemeFor(Theme.Hell);

	/// <summary>
	/// Die aktuellen Farben basierend auf aktivem Theme und Richtung.
	/// </summary>
	[JsonIgnore]
	public ColorSettings Colors => ActiveTheme.GetColors(CurrentRichtung);

	/// <summary>
	/// Aktiviert ein Theme anhand der ID (Built-in oder Custom).
	/// </summary>
	public void ActivateTheme(Guid id)
	{
		if (AllThemes.Any(t => t.Id == id))
			ActiveThemeId = id;
	}

	/// <summary>
	/// Das Theme, das fuer Hell bzw. Dunkel steht: das so gekennzeichnete eigene Theme, sonst das
	/// Standard-Theme. Nur diese beiden sind ueber /settings, NetMQ und REST waehlbar.
	/// </summary>
	public ITheme ThemeFor(Theme kennzeichen) =>
		(ITheme?)CustomThemes.FirstOrDefault(t => t.BaseTheme == kennzeichen)
		?? _builtInThemes.First(t => t.ThemeType == kennzeichen);

	/// <summary>
	/// Ob gerade Hell oder Dunkel gilt. Ein Theme ohne Kennzeichen (nur auf /themes angesehen) zaehlt
	/// als Hell - wie bei GetSettings.
	/// </summary>
	[JsonIgnore]
	public Theme ActiveKennzeichen => ActiveTheme switch
	{
		BuiltInTheme builtIn => builtIn.ThemeType,
		CustomTheme custom => custom.BaseTheme ?? Theme.Hell,
		_ => Theme.Hell
	};

	/// <summary>Schaltet zwischen Hell und Dunkel um.</summary>
	public void ToggleTheme()
	{
		var next = ActiveKennzeichen == Theme.Hell ? Theme.Dunkel : Theme.Hell;
		ActiveThemeId = ThemeFor(next).Id;
	}

	/// <summary>
	/// Legt ein eigenes Theme an oder ersetzt es. Sein Kennzeichen (Hell/Dunkel) wird dabei allen
	/// anderen Themes entzogen. War gerade Hell oder Dunkel aktiv, bleibt diese Wahl aktiv.
	/// </summary>
	public void AddOrUpdateCustomTheme(CustomTheme theme)
	{
		// Vom aktiven Theme abgelesen, bevor sich Kennzeichen verschieben. Das uebergebene Theme darf
		// dasselbe Objekt wie in der Liste sein (/themes bearbeitet es direkt).
		Theme? shown = ActiveTheme.Id == theme.Id ? null : ActiveTheme switch
		{
			BuiltInTheme builtIn => builtIn.ThemeType,
			CustomTheme custom => custom.BaseTheme,
			_ => null
		};

		var idx = CustomThemes.FindIndex(t => t.Id == theme.Id);
		if (idx >= 0)
			CustomThemes[idx] = theme;
		else
			CustomThemes.Add(theme);

		if (theme.BaseTheme is not null)
		{
			foreach (var other in CustomThemes.Where(t => t.Id != theme.Id && t.BaseTheme == theme.BaseTheme))
				other.BaseTheme = null;
		}

		// Das gerade bearbeitete Theme bleibt sichtbar, auch wenn sich sein Kennzeichen aendert.
		if (shown is not null)
			ActiveThemeId = ThemeFor(shown.Value).Id;
	}

	/// <summary>
	/// Aeltere Dateien koennen mehrere Themes mit demselben Kennzeichen enthalten. Es bleibt beim
	/// aktiven, sonst beim ersten; die anderen verlieren nur das Kennzeichen, nicht ihre Farben.
	/// </summary>
	/// <returns>true, wenn etwas geaendert wurde.</returns>
	public bool EnsureUniqueThemeMarks()
	{
		var surplus = CustomThemes
			.Where(t => t.BaseTheme is not null)
			.GroupBy(t => t.BaseTheme)
			.SelectMany(g => g.OrderByDescending(t => t.Id == ActiveThemeId).Skip(1))
			.ToList();

		foreach (var theme in surplus)
			theme.BaseTheme = null;

		return surplus.Count > 0;
	}

	/// <summary>
	/// Uebernimmt die frueher pro Theme gespeicherte Rahmenstaerke in die zentrale Einstellung.
	/// </summary>
	/// <remarks>
	/// Standardmaessig ist der Rahmen aus. Hatte ein Theme ihn eingeschaltet, bleibt er ein und
	/// behaelt dessen Staerke (das aktive Theme hat Vorrang). Die alten
	/// Werte werden danach entfernt; ein zweiter Aufruf aendert nichts mehr.
	/// </remarks>
	/// <returns>true, wenn alte Werte gefunden wurden.</returns>
	public bool MigrateLegacyAnspielFrame()
	{
		var legacy = CustomThemes.Where(t => t.LegacyShowFrameOnAnspiel is not null || t.LegacyFrameWidthPx is not null).ToList();
		if (legacy.Count == 0)
			return false;

		var source = legacy
			.Where(t => t.LegacyShowFrameOnAnspiel == true && t.LegacyFrameWidthPx is not null)
			.OrderByDescending(t => t.Id == ActiveThemeId)
			.FirstOrDefault();

		if (source is not null)
		{
			AnspielFrame.ShowFrame = true;
			AnspielFrame.FrameWidthPx = source.LegacyFrameWidthPx!.Value;
		}

		foreach (var theme in legacy)
		{
			theme.LegacyShowFrameOnAnspiel = null;
			theme.LegacyFrameWidthPx = null;
		}

		return true;
	}

	/// <summary>
	/// Entfernt ein Custom Theme. War es aktiv, gilt das Standard-Theme derselben Seite, ohne
	/// Kennzeichen Hell.
	/// </summary>
	public void RemoveCustomTheme(Guid id)
	{
		var kennzeichen = CustomThemes.FirstOrDefault(t => t.Id == id)?.BaseTheme ?? Theme.Hell;
		CustomThemes.RemoveAll(t => t.Id == id);

		if (ActiveThemeId == id)
			ActiveThemeId = ThemeFor(kennzeichen).Id;
	}
}
