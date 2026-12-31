using StockTvBlazor.Settings;
using System.Text;
using System.Text.Json.Nodes;

namespace StockTvBlazor.Tests.Settings;

/// <summary>Export der Seite /themes und Pruefung einer Datei vor dem Import.</summary>
public class ThemesExportFileTests
{
	private static readonly Guid ThemeId = new("11111111-1111-1111-1111-111111111111");

	private static UiSettings CreateUi()
	{
		var ui = new UiSettings
		{
			MidColumnWidth = 80,
			FontFamily = "Barlow Semi Condensed",
			AnspielFrame = new AnspielFrameSettings { ShowFrame = true, FrameWidthPx = 5, WechselJeKehre = true }
		};
		ui.TableLayout.CenterRowHeaderHeight = 17.5; // Summe ungleich 100 ist erlaubt
		ui.CellFontWeight.TeamNameWeight = 900;
		ui.AddOrUpdateCustomTheme(new CustomTheme
		{
			Id = ThemeId,
			Name = "Halle",
			BaseTheme = UiSettings.Theme.Dunkel,
			Colors = new ColorSettings { BackgroundColor = "#123456" }
		});
		ui.ActivateTheme(ThemeId);
		return ui;
	}

	private static string Export(UiSettings ui) => Encoding.UTF8.GetString(ThemesExportFile.FromSettings(ui).ToJson());

	/// <summary>Gueltige Datei mit einer Aenderung; prueft, dass sie genau deshalb abgelehnt wird.</summary>
	private static void AssertRejected(string expected, Action<JsonNode> change)
	{
		var node = JsonNode.Parse(Export(CreateUi()))!;
		change(node);

		var result = ThemesExportFile.Parse(node.ToJsonString());

		Assert.Null(result.File);
		Assert.Contains(expected, Assert.Single(result.Errors));
	}

	[Fact]
	public void ExportThenParse_KeepsAllValues()
	{
		var result = ThemesExportFile.Parse(Export(CreateUi()));

		Assert.Empty(result.Errors);
		var file = result.File!;
		Assert.Equal(ThemeId, file.ActiveThemeId);
		Assert.Equal(80, file.MidColumnWidth);
		Assert.Equal(17.5, file.TableLayout.CenterRowHeaderHeight);
		Assert.Equal(900, file.CellFontWeight.TeamNameWeight);
		Assert.Equal("Barlow Semi Condensed", file.FontFamily);
		Assert.True(file.AnspielFrame.ShowFrame);
		Assert.True(file.AnspielFrame.WechselJeKehre);
		Assert.Equal(5, file.AnspielFrame.FrameWidthPx);

		var theme = Assert.Single(file.CustomThemes);
		Assert.Equal("Halle", theme.Name);
		Assert.Equal(UiSettings.Theme.Dunkel, theme.BaseTheme);
		Assert.Equal("#123456", theme.Colors.BackgroundColor);
	}

	[Fact]
	public void Export_OfDefaultsAndLegacyValues_IsImportable()
	{
		Assert.Empty(ThemesExportFile.Parse(Export(new UiSettings())).Errors);

		var legacy = new UiSettings { FontFamily = "Arial", AnspielFrame = new AnspielFrameSettings { FrameWidthPx = 50 } };
		var result = ThemesExportFile.Parse(Export(legacy));

		Assert.Empty(result.Errors);
		Assert.Equal("", result.File!.FontFamily);
		Assert.Equal(AnspielFrameSettings.MaxWidthPx, result.File.AnspielFrame.FrameWidthPx);
	}

	[Theory]
	[InlineData("")]
	[InlineData("kein json")]
	[InlineData("null")]
	[InlineData("[]")]
	[InlineData("{}")]
	[InlineData("""{ "Format": 5 }""")]
	[InlineData("""{ "General": {}, "Game": {}, "UI": {} }""")]
	[InlineData("""{ "Format": "StockTV-Themes" }""")]
	[InlineData("""{ "Format": "StockTV-Themes", "Version": "1" }""")]
	public void Parse_ForeignOrBrokenFile_IsRejected(string json)
	{
		var result = ThemesExportFile.Parse(json);

		Assert.Null(result.File);
		Assert.Single(result.Errors);
	}

	[Fact]
	public void Parse_NewerVersion_AsksForUpdate() =>
		AssertRejected("aktualisieren", n => n["Version"] = ThemesExportFile.CurrentVersion + 1);

	[Theory]
	[InlineData("ActiveThemeId")]
	[InlineData("CustomThemes")]
	[InlineData("MidColumnWidth")]
	[InlineData("TableLayout")]
	[InlineData("CellFontWeight")]
	[InlineData("FontFamily")]
	[InlineData("AnspielFrame")]
	public void Parse_MissingOrNullSection_IsRejected(string section)
	{
		AssertRejected(section, n => n.AsObject().Remove(section));
		AssertRejected(section, n => n[section] = null);
	}

	[Theory]
	[InlineData("red")]
	[InlineData("#fff")]
	[InlineData("#123456\n")]
	[InlineData("#123456;} body{display:none")]
	[InlineData(null)]
	public void Parse_InvalidColor_IsRejected(string? color) =>
		AssertRejected("ForegroundA", n => n["CustomThemes"]![0]!["Colors"]!["ForegroundA"] = color);

	[Fact]
	public void Parse_InvalidTheme_IsRejected()
	{
		AssertRejected("keinen Namen", n => n["CustomThemes"]![0]!["Name"] = " ");
		AssertRejected("keinen Namen", n => n["CustomThemes"]![0]!["Name"] = null);
		AssertRejected("keine Farben", n => n["CustomThemes"]![0]!["Colors"] = null);
		AssertRejected("Verwenden als", n => n["CustomThemes"]![0]!["BaseTheme"] = 7);
		AssertRejected("ist leer", n => n["CustomThemes"]!.AsArray().Add(null));
		AssertRejected("ungültigen Wert", n => n["CustomThemes"]![0]!["Id"] = "abc");
		AssertRejected("ungültige ID", n =>
		{
			n["CustomThemes"]![0]!["Id"] = UiSettings.HellThemeId;
			n["ActiveThemeId"] = UiSettings.HellThemeId;
		});
	}

	[Fact]
	public void Parse_DuplicateIdOrMark_IsRejected()
	{
		AssertRejected("dieselbe ID", n =>
		{
			var copy = n["CustomThemes"]![0]!.DeepClone();
			copy["BaseTheme"] = null;
			n["CustomThemes"]!.AsArray().Add(copy);
		});
		AssertRejected("Dunkel-Theme", n =>
		{
			var copy = n["CustomThemes"]![0]!.DeepClone();
			copy["Id"] = Guid.NewGuid();
			n["CustomThemes"]!.AsArray().Add(copy);
		});
	}

	[Fact]
	public void Parse_ValueOutOfRange_IsRejected()
	{
		AssertRejected("MidColumnWidth", n => n["MidColumnWidth"] = 101);
		AssertRejected("ZielRowMidCWidth", n => n["TableLayout"]!["ZielRowMidCWidth"] = -1);
		AssertRejected("ZielSummeWeight", n => n["CellFontWeight"]!["ZielSummeWeight"] = 450);
		AssertRejected("ZielSummeWeight", n => n["CellFontWeight"]!["ZielSummeWeight"] = 1000);
		AssertRejected("Comic Sans", n => n["FontFamily"] = "Comic Sans");
		AssertRejected("Rahmenstärke", n => n["AnspielFrame"]!["FrameWidthPx"] = 0);
		AssertRejected("ausgewählte Theme", n => n["ActiveThemeId"] = Guid.NewGuid());
		AssertRejected("ungültigen Wert", n => n["MidColumnWidth"] = "breit");
	}

	[Fact]
	public void Parse_SeveralErrors_ReportsAll()
	{
		var node = JsonNode.Parse(Export(CreateUi()))!;
		node["MidColumnWidth"] = 500;
		node["FontFamily"] = "Comic Sans";

		Assert.Equal(2, ThemesExportFile.Parse(node.ToJsonString()).Errors.Count);
	}
}
