using Bunit;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using StockTvBlazor.Components.Pages.SettingPages;
using StockTvBlazor.Services;
using StockTvBlazor.Settings;
using Richtung = StockTvBlazor.Settings.UiSettings.Richtung;

namespace StockTvBlazor.Tests.Components;

public class CustomThemePageTests : BunitContext
{
	/// <summary>Ein neues Theme sieht aus wie seine Vorlage - in beiden Spielrichtungen.</summary>
	[Theory]
	[InlineData(Richtung.Links)]
	[InlineData(Richtung.Rechts)]
	public async Task NewTheme_LooksLikeTemplate(Richtung richtung)
	{
		var settings = new SettingsService(NullLogger<SettingsService>.Instance, new FileLoggerProvider());
		await settings.InitializeAsync();
		var ui = settings.CurrentSettings.UI = new UiSettings { CurrentRichtung = richtung };
		Services.AddSingleton(settings);

		var cut = Render<CustomThemePage>();
		cut.Find(".btn-new").Click();
		cut.Find(".btn-save").Click();

		var theme = Assert.Single(ui.CustomThemes);
		foreach (var shown in Enum.GetValues<Richtung>())
			Assert.Equivalent(ui.ThemeFor(UiSettings.Theme.Hell).GetColors(shown), theme.GetColors(shown));
	}
}
