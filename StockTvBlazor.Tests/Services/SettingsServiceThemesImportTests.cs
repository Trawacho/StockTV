using Microsoft.Extensions.Logging.Abstractions;
using StockTvBlazor.Services;
using StockTvBlazor.Settings;
using Theme = StockTvBlazor.Settings.UiSettings.Theme;

namespace StockTvBlazor.Tests.Services;

public class SettingsServiceThemesImportTests
{
	private static async Task<SettingsService> CreateServiceAsync()
	{
		var service = new SettingsService(NullLogger<SettingsService>.Instance, new FileLoggerProvider());
		await service.InitializeAsync();
		service.CurrentSettings.UI = new UiSettings();
		return service;
	}

	[Fact]
	public async Task Import_AddsAndUpdatesThemes_KeepsOthers()
	{
		var service = await CreateServiceAsync();
		var ui = service.CurrentSettings.UI;
		var eigenes = new CustomTheme { Name = "Eigenes", BaseTheme = Theme.Hell };
		var alt = new CustomTheme { Name = "Alt", BaseTheme = Theme.Dunkel };
		ui.AddOrUpdateCustomTheme(eigenes);
		ui.AddOrUpdateCustomTheme(alt);

		var neu = new CustomTheme { Name = "Neu", BaseTheme = Theme.Hell, LegacyFrameWidthPx = 4 };
		service.ImportThemes(new ThemesExportFile
		{
			ActiveThemeId = neu.Id,
			CustomThemes = [new CustomTheme { Id = alt.Id, Name = "Aktualisiert", BaseTheme = Theme.Dunkel }, neu]
		});

		Assert.Equal(["Eigenes", "Aktualisiert", "Neu"], ui.CustomThemes.Select(t => t.Name));
		Assert.Null(eigenes.BaseTheme); // Kennzeichen aus der Datei gewinnt
		Assert.Equal(neu.Id, ui.ThemeFor(Theme.Hell).Id);
		Assert.Equal(alt.Id, ui.ThemeFor(Theme.Dunkel).Id);
		Assert.Equal(neu.Id, ui.ActiveThemeId);
		Assert.Null(neu.LegacyFrameWidthPx);
	}

	[Fact]
	public async Task Import_ReplacesSections_LeavesLaneSettings_NotifiesOnce()
	{
		var service = await CreateServiceAsync();
		var settings = service.CurrentSettings;
		settings.General.BahnNummer = 3;
		settings.Game.CurrentModus = GameSettings.Modus.BestOf;
		settings.UI.CurrentRichtung = UiSettings.Richtung.Rechts;
		var raised = 0;
		service.OnSettingsChanged += () => raised++;

		service.ImportThemes(new ThemesExportFile
		{
			ActiveThemeId = UiSettings.DunkelThemeId,
			MidColumnWidth = 70,
			TableLayout = new TableLayoutSettings { CenterRowHeaderHeight = 20 },
			CellFontWeight = new CellFontWeightSettings { TeamNameWeight = 800 },
			FontFamily = "Roboto Condensed",
			AnspielFrame = new AnspielFrameSettings { ShowFrame = true, FrameWidthPx = 7 }
		});

		Assert.Equal(1, raised);
		Assert.Equal(UiSettings.DunkelThemeId, settings.UI.ActiveThemeId);
		Assert.Equal(70, settings.UI.MidColumnWidth);
		Assert.Equal(20, settings.UI.TableLayout.CenterRowHeaderHeight);
		Assert.Equal(800, settings.UI.CellFontWeight.TeamNameWeight);
		Assert.Equal("Roboto Condensed", settings.UI.FontFamily);
		Assert.Equal(7, settings.UI.AnspielFrame.FrameWidthPx);

		Assert.Equal(3, settings.General.BahnNummer);
		Assert.Equal(GameSettings.Modus.BestOf, settings.Game.CurrentModus);
		Assert.Equal(UiSettings.Richtung.Rechts, settings.UI.CurrentRichtung);
	}
}
