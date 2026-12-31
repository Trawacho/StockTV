using StockTvBlazor.Services;
using System.Globalization;
using System.Reflection;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace StockTvBlazor.Settings;

/// <summary>
/// Exportdatei der Seite /themes: alles, was dort in den vier Reitern eingestellt wird. Dient dazu,
/// das Aussehen einer Bahn auf andere zu uebertragen - Bahnnummer, Modus und Richtung fehlen deshalb.
/// </summary>
public partial class ThemesExportFile
{
	public const string FormatName = "StockTV-Themes";
	public const int CurrentVersion = 1;

	public string Format { get; set; } = FormatName;
	public int Version { get; set; } = CurrentVersion;
	public DateTimeOffset? ExportedAtUtc { get; set; }

	public Guid ActiveThemeId { get; set; }
	public List<CustomTheme> CustomThemes { get; set; } = [];
	public int MidColumnWidth { get; set; }
	public TableLayoutSettings TableLayout { get; set; } = new();
	public CellFontWeightSettings CellFontWeight { get; set; } = new();
	public string FontFamily { get; set; } = "";
	public AnspielFrameSettings AnspielFrame { get; set; } = new();

	/// <summary>Muessen in der Datei stehen, sonst wuerde der Import sie still auf Standard setzen.</summary>
	private static readonly string[] _requiredSections =
	[
		nameof(ActiveThemeId), nameof(CustomThemes), nameof(MidColumnWidth), nameof(TableLayout),
		nameof(CellFontWeight), nameof(FontFamily), nameof(AnspielFrame)
	];

	private static readonly JsonSerializerOptions _jsonOptions = new() { WriteIndented = true };

	// \z statt $: $ liesse einen Zeilenumbruch am Ende zu.
	[GeneratedRegex(@"^#[0-9a-fA-F]{6}\z")]
	private static partial Regex HexColor();

	/// <summary>Ergebnis der Pruefung: entweder die Datei oder mindestens ein Fehler.</summary>
	public sealed record ParseResult(ThemesExportFile? File, IReadOnlyList<string> Errors);

	public static ThemesExportFile FromSettings(UiSettings ui) => new()
	{
		ExportedAtUtc = DateTimeOffset.UtcNow,
		ActiveThemeId = ui.ActiveTheme.Id,
		CustomThemes = ui.CustomThemes,
		MidColumnWidth = ui.MidColumnWidth,
		TableLayout = ui.TableLayout,
		CellFontWeight = ui.CellFontWeight,
		// Aeltere Konfigurationen koennen eine Systemschrift enthalten, die ohnehin nicht mehr gilt.
		FontFamily = FontService.Resolve(ui.FontFamily) == ui.FontFamily ? ui.FontFamily : "",
		AnspielFrame = new AnspielFrameSettings
		{
			ShowFrame = ui.AnspielFrame.ShowFrame,
			FrameWidthPx = ui.AnspielFrame.EffectiveWidthPx,
			WechselJeKehre = ui.AnspielFrame.WechselJeKehre
		}
	};

	public byte[] ToJson() => JsonSerializer.SerializeToUtf8Bytes(this, _jsonOptions);

	/// <summary>Liest und prueft eine Exportdatei. Aendert keine Einstellungen.</summary>
	public static ParseResult Parse(string json)
	{
		try
		{
			using var document = JsonDocument.Parse(json);

			// Kopf zuerst: Eine neuere Version darf anders aufgebaut sein und soll trotzdem die
			// passende Meldung liefern.
			var headerErrors = CheckHeader(document.RootElement);
			if (headerErrors.Count > 0)
				return new ParseResult(null, headerErrors);

			var file = document.RootElement.Deserialize<ThemesExportFile>(_jsonOptions)!;
			var errors = file.Validate();

			return errors.Count > 0 ? new ParseResult(null, errors) : new ParseResult(file, []);
		}
		catch (JsonException ex)
		{
			var where = string.IsNullOrEmpty(ex.Path) || ex.Path == "$" ? "" : $" (bei {ex.Path})";
			return new ParseResult(null, [$"Die Datei ist kein gültiges JSON oder enthält einen ungültigen Wert{where}."]);
		}
	}

	private static List<string> CheckHeader(JsonElement root)
	{
		if (root.ValueKind != JsonValueKind.Object
			|| !root.TryGetProperty(nameof(Format), out var format)
			|| format.ValueKind != JsonValueKind.String
			|| format.GetString() != FormatName)
			return ["Das ist keine Exportdatei der StockTV-Themes-Seite."];

		if (!root.TryGetProperty(nameof(Version), out var versionElement)
			|| versionElement.ValueKind != JsonValueKind.Number
			|| !versionElement.TryGetInt32(out var version)
			|| version < 1)
			return ["Die Versionsangabe der Datei fehlt oder ist ungültig."];

		if (version > CurrentVersion)
			return ["Die Datei stammt aus einer neueren StockTV-Version. Bitte dieses Gerät zuerst aktualisieren."];

		return _requiredSections
			.Where(name => !root.TryGetProperty(name, out var section) || section.ValueKind == JsonValueKind.Null)
			.Select(name => $"Der Bereich „{name}“ fehlt.")
			.ToList();
	}

	private List<string> Validate()
	{
		var errors = new List<string>();

		ValidateThemes(errors);

		if (!IsBuiltInId(ActiveThemeId) && !CustomThemes.Any(t => t?.Id == ActiveThemeId))
			errors.Add("Das ausgewählte Theme ist nicht in der Datei enthalten.");

		if (MidColumnWidth is < 0 or > 100)
			errors.Add($"Tabellenstruktur: {nameof(MidColumnWidth)} muss zwischen 0 und 100 liegen.");

		// Eine Summe ungleich 100 % ist kein Fehler: Der Editor laesst sie zu und warnt nur.
		foreach (var (name, value) in Values<double>(TableLayout))
		{
			if (value is not (>= 0 and <= 100))
				errors.Add($"Tabellenstruktur: {name} muss zwischen 0 und 100 liegen (ist {Text(value)}).");
		}

		foreach (var (name, value) in Values<double>(CellFontWeight))
		{
			if (value is not (>= 100 and <= 900) || value % 100 != 0)
				errors.Add($"Schrift: {name} muss eine Stärke von 100 bis 900 in 100er-Schritten sein (ist {Text(value)}).");
		}

		if (FontFamily != "" && FontService.Resolve(FontFamily) != FontFamily)
			errors.Add($"Schrift: Die Schriftart „{FontFamily}“ gibt es auf diesem Gerät nicht.");

		if (AnspielFrame.FrameWidthPx is < AnspielFrameSettings.MinWidthPx or > AnspielFrameSettings.MaxWidthPx)
			errors.Add($"Anspiel: Die Rahmenstärke muss zwischen {AnspielFrameSettings.MinWidthPx} und {AnspielFrameSettings.MaxWidthPx} liegen.");

		return errors;
	}

	private void ValidateThemes(List<string> errors)
	{
		var ids = new HashSet<Guid>();
		var marks = new HashSet<UiSettings.Theme>();

		for (var i = 0; i < CustomThemes.Count; i++)
		{
			var theme = CustomThemes[i];

			// Trotz der Typen kann JSON hier ueberall null liefern.
			if (theme is null)
			{
				errors.Add($"Theme {i + 1} ist leer.");
				continue;
			}

			var label = string.IsNullOrWhiteSpace(theme.Name) ? $"Theme {i + 1}" : $"Theme „{theme.Name}“";

			if (string.IsNullOrWhiteSpace(theme.Name))
				errors.Add($"{label} hat keinen Namen.");

			if (theme.Id == Guid.Empty || IsBuiltInId(theme.Id))
				errors.Add($"{label} hat eine ungültige ID.");
			else if (!ids.Add(theme.Id))
				errors.Add($"{label} hat dieselbe ID wie ein anderes Theme.");

			if (theme.BaseTheme is { } mark)
			{
				if (!Enum.IsDefined(mark))
					errors.Add($"{label}: „Verwenden als“ hat einen ungültigen Wert.");
				else if (!marks.Add(mark))
					errors.Add($"{label}: Es gibt schon ein anderes {mark}-Theme in der Datei.");
			}

			if (theme.Colors is null)
			{
				errors.Add($"{label} hat keine Farben.");
				continue;
			}

			// Die Werte landen ungefiltert in einem <style>-Block (ThemeHandler).
			foreach (var (name, value) in Values<string>(theme.Colors))
			{
				if (value is null || !HexColor().IsMatch(value))
					errors.Add($"{label}: {name} ist keine Farbe der Form #rrggbb.");
			}
		}
	}

	private static bool IsBuiltInId(Guid id) => id == UiSettings.HellThemeId || id == UiSettings.DunkelThemeId;

	private static string Text(double value) => value.ToString(CultureInfo.InvariantCulture);

	/// <summary>Alle Eigenschaften eines Typs - so sind spaeter ergaenzte Felder gleich mitgeprueft.</summary>
	private static IEnumerable<(string Name, T? Value)> Values<T>(object source) =>
		source.GetType()
			.GetProperties(BindingFlags.Public | BindingFlags.Instance)
			.Where(p => p.PropertyType == typeof(T))
			.Select(p => (p.Name, (T?)p.GetValue(source)));
}
